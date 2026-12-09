import Foundation
import XCTest
@testable import GarminBar

@MainActor final class PerformanceTests: XCTestCase {
    func testRequestPoolBoundsConcurrencyAndPreservesInputOrder() async {
        var active = 0, peak = 0
        let result = await GarminRequestPool.map(Array(0..<28), limit: 6) { input in
            active += 1; peak = max(peak, active)
            try? await Task.sleep(nanoseconds: UInt64(7 - input % 6) * 1_000_000)
            active -= 1
            return input
        }
        XCTAssertEqual(result, Array(0..<28))
        XCTAssertEqual(peak, 6); XCTAssertEqual(active, 0)
    }
    func testCancelledPoolStopsRefillingAndDrainsChildren() async {
        var started = 0, active = 0
        let task = Task {
            await GarminRequestPool.map(Array(0..<28), limit: 4) { input in
                started += 1; active += 1
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                active -= 1
                return input
            }
        }
        while started < 4 { await Task.yield() }
        task.cancel()
        let result = await task.value
        XCTAssertTrue(result.isEmpty); XCTAssertEqual(started, 4); XCTAssertEqual(active, 0)
    }
    func testEmptyAndSingleLanePools() async {
        let empty = await GarminRequestPool.map([Int](), limit: 6) { $0 }
        let serial = await GarminRequestPool.map([1, 2, 3], limit: 0) { $0 * 2 }
        XCTAssertTrue(empty.isEmpty); XCTAssertEqual(serial, [2, 4, 6])
    }
    private func root() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wristbeam-perf-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    private let day = GarminHRV.date("2026-01-02")!
    private func journal(_ root: URL, value: Int) throws {
        let stamp = ISO8601DateFormatter().string(from: day.addingTimeInterval(3600))
        try GarminPrivateFile.write(Data("{\"kind\":\"heartRate\",\"value\":\(value),\"timestamp\":\"\(stamp)\",\"origin\":\"watch\"}\n".utf8), to: root.appendingPathComponent("2026-01-02.jsonl"))
    }
    func testHistoryCacheInvalidatesSameSizeRewriteAndDeletion() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        try journal(r, value: 70)
        let reader = HealthHistoryReader(telemetry: r), now = day.addingTimeInterval(172800)
        let first = reader.read(day: day, now: now)
        XCTAssertTrue(first.issues.isEmpty)
        XCTAssertTrue(reader.read(day: day, now: now).usedIndex)
        try journal(r, value: 90)
        XCTAssertEqual(reader.read(day: day, now: now).series[.heartRate]?.latest?.value, 90)
        try FileManager.default.removeItem(at: r.appendingPathComponent("2026-01-02.jsonl"))
        XCTAssertTrue(reader.read(day: day, now: now).series.isEmpty)
    }
    func testHistoryCacheSeparatesAccountsAndTracksChartWrites() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        let a = MetricSeriesStore(directory: r.appendingPathComponent("a")), b = MetricSeriesStore(directory: r.appendingPathComponent("b"))
        var series = MetricDaySeries(kind: .heartRate, day: day, points: [.init(timestamp: day, value: 60)], source: "fixture", refreshedAt: day)
        try a.saveChecked([.heartRate: series], day: day)
        let reader = HealthHistoryReader(telemetry: r, charts: a), now = day.addingTimeInterval(172800)
        XCTAssertEqual(reader.read(day: day, now: now).series[.heartRate]?.latest?.value, 60)
        XCTAssertTrue(reader.read(day: day, now: now).usedIndex)
        XCTAssertTrue(HealthHistoryReader(telemetry: r, charts: b).read(day: day, now: now).series.isEmpty)
        series.points[0].value = 80
        try a.saveChecked([.heartRate: series], day: day)
        XCTAssertEqual(reader.read(day: day, now: now).series[.heartRate]?.latest?.value, 80)
    }
    func testBinaryIndexSurvivesMemoryEvictionAndCorruptionFallsBack() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        try journal(r, value: 70)
        let reader = HealthHistoryReader(telemetry: r), now = day.addingTimeInterval(172800)
        let expected = reader.read(day: day, now: now)
        let index = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: r.appendingPathComponent("Index"), includingPropertiesForKeys: nil).first { $0.pathExtension == "bplist" })
        HealthHistoryReader.invalidateCaches()
        let restored = reader.read(day: day, now: now)
        XCTAssertTrue(restored.usedIndex); XCTAssertEqual(restored.series, expected.series)
        try Data("corrupt".utf8).write(to: index)
        HealthHistoryReader.invalidateCaches()
        let repaired = reader.read(day: day, now: now)
        XCTAssertEqual(repaired.series, expected.series); XCTAssertTrue(repaired.issues.isEmpty)
        XCTAssertTrue(try Data(contentsOf: index).starts(with: Data("bplist".utf8)))
    }
    func testInPlaceRewriteWithRestoredMTimeInvalidatesCache() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        try journal(r, value: 70)
        let file = r.appendingPathComponent("2026-01-02.jsonl"), reader = HealthHistoryReader(telemetry: r), now = day.addingTimeInterval(172800)
        _ = reader.read(day: day, now: now)
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let original = try String(contentsOf: file, encoding: .utf8)
        let handle = try FileHandle(forWritingTo: file)
        try handle.write(contentsOf: Data(original.replacingOccurrences(of: "70", with: "90").utf8)); try handle.close()
        try FileManager.default.setAttributes([.modificationDate: attributes[.modificationDate]!], ofItemAtPath: file.path)
        XCTAssertEqual(reader.read(day: day, now: now).series[.heartRate]?.latest?.value, 90)
    }
    func testCurrentDayNeverCachesFutureFilteredResult() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        try journal(r, value: 70)
        let reader = HealthHistoryReader(telemetry: r)
        XCTAssertNil(reader.read(day: day, now: day).series[.heartRate]?.latest)
        XCTAssertEqual(reader.read(day: day, now: day.addingTimeInterval(7200)).series[.heartRate]?.latest?.value, 70)
        XCTAssertFalse(reader.read(day: day, now: day.addingTimeInterval(7200)).usedIndex)
    }
    func testHistoryCacheClearRejectsOldResultsAndSnapshotWrites() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        try journal(r, value: 70)
        let reader = HealthHistoryReader(telemetry: r), now = day.addingTimeInterval(172800)
        _ = reader.read(day: day, now: now)
        let generation = MetricSeriesStore.currentGeneration
        try MetricSeriesStore.clearingHistory { try FileManager.default.removeItem(at: r) }
        XCTAssertTrue(reader.read(day: day, now: now).series.isEmpty)
        let file = r.appendingPathComponent("Latest.bplist")
        try LatestMetricsSnapshot.save([.init(kind: .steps, value: 123, source: "fixture")], owner: "a", file: file, generation: generation)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    func testSnapshotScopeFreshnessAndPrivateSizeBound() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        let file = r.appendingPathComponent("Latest.bplist"), now = Date()
        let samples = [MetricSample(kind: .steps, value: 123, source: "fixture", timestamp: now, origin: .cloud, timestampIsMeasurement: false),
                       MetricSample(kind: .heartRate, value: 70, source: "watch", timestamp: now, origin: .watch),
                       MetricSample(kind: .hrvNight, value: 50, source: "fixture", timestamp: now, origin: .cloud)]
        try LatestMetricsSnapshot.save(samples, owner: "a", file: file, generation: MetricSeriesStore.currentGeneration)
        let own = LatestMetricsSnapshot.load(file: file, owner: "a", now: now)
        XCTAssertEqual(own.count, 2); XCTAssertEqual(own.first?.timestampIsMeasurement, false)
        XCTAssertEqual(LatestMetricsSnapshot.load(file: file, owner: "b", now: now).map(\.kind), [.heartRate])
        XCTAssertEqual(LatestMetricsSnapshot.load(file: file, owner: "", now: now).map(\.kind), [.heartRate])
        XCTAssertTrue(LatestMetricsSnapshot.load(file: file, owner: "a", now: now.addingTimeInterval(86401)).isEmpty)
        XCTAssertTrue(try Data(contentsOf: file).count < 4096)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o600)
    }
    func testSnapshotCorruptionAndOversizeFailClosed() throws {
        let r = try root(); defer { try? FileManager.default.removeItem(at: r) }
        let file = r.appendingPathComponent("Latest.bplist")
        try Data("invalid".utf8).write(to: file)
        XCTAssertTrue(LatestMetricsSnapshot.load(file: file, owner: "a").isEmpty)
        try Data(repeating: 0, count: 8193).write(to: file)
        XCTAssertTrue(LatestMetricsSnapshot.load(file: file, owner: "a").isEmpty)
    }
    func testChartCacheInvalidatesMiddlePointAndWidthAndDomain() {
        let cache = ChartSamplingCache(), domain = day...day.addingTimeInterval(86400)
        var series = MetricDaySeries(kind: .heartRate, day: day,
            points: (0..<10000).map { .init(timestamp: day.addingTimeInterval(Double($0)), value: Double($0 % 30)) }, source: "fixture", refreshedAt: day)
        let first = cache.sampled(series, width: 20, domain: domain)
        XCTAssertEqual(first, cache.sampled(series, width: 20, domain: domain))
        series.points[5000].value = 250
        XCTAssertEqual(cache.sampled(series, width: 20, domain: domain).maximum, 250)
        XCTAssertEqual(cache.sampled(series, width: 200, domain: domain), series.sampled(width: 200, domain: domain))
        let zoom = day.addingTimeInterval(4000)...day.addingTimeInterval(6000)
        XCTAssertEqual(cache.sampled(series, width: 20, domain: zoom), series.sampled(width: 20, domain: zoom))
    }
    func testMenuProjectionChangesOnlyForRenderedValues() {
        let first = MenuBarPresentation(readings: [.init(kind: .steps, value: "123")], additionalCount: 0, accessibilityText: "fixture", dark: false)
        var changed = first
        XCTAssertEqual(first, changed)
        changed.dark = true; XCTAssertNotEqual(first, changed)
        changed = first; changed.readings[0].value = "124"; XCTAssertNotEqual(first, changed)
        changed = first; changed.accessibilityText = "new"; XCTAssertNotEqual(first, changed)
    }
}
