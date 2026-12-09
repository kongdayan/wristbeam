import Foundation
import CoreFoundation
import Darwin

struct HealthHistoryResult: Codable {
    var series: [MetricKind: MetricDaySeries] = [:]
    var issues: [String] = []
    var usedIndex = false
}

/// The same local-only query is used by UI, export and developer clients.
/// Call on a utility task; it never performs networking or changes account state.
struct HealthHistoryReader {
    static func invalidateCaches() { HistoryReadCache.shared.removeAll() }
    let telemetry: URL
    var charts: MetricSeriesStore?
    var legacyCharts: MetricSeriesStore?

    func read(day: Date, now: Date = Date()) -> HealthHistoryResult {
        let generation = MetricSeriesStore.currentGeneration
        let start = Calendar.current.startOfDay(for: day)
        let completed = Calendar.current.date(byAdding: .day, value: 1, to: start).map { $0 <= now } == true
        let files = [telemetry.appendingPathComponent(GarminHealthMetrics.calendarDate(day) + ".jsonl"), charts?.file(day), legacyCharts?.file(day)].compactMap { $0 }
        let key = HistoryReadCache.Key(files: files.map(\.path), day: start, timeZone: TimeZone.current.identifier, generation: generation)
        let stamps = try? files.map { try HistoryReadCache.Stamp.read($0) }
        let cacheFile = telemetry.appendingPathComponent("Index").appendingPathComponent(
            GarminHealthMetrics.calendarDate(day) + "-" + GarminPrivateFile.digest(Data(key.files.joined(separator: "\n").utf8)) + ".bplist")
        if completed, let stamps {
            if var cached = HistoryReadCache.shared.load(key, stamps: stamps) {
                cached.usedIndex = true
                return MetricSeriesStore.currentGeneration == generation ? cached : HealthHistoryResult()
            }
            if let bytes = try? Data(contentsOf: cacheFile, options: .mappedIfSafe),
               let cached = try? PropertyListDecoder().decode(HistoryReadCache.Disk.self, from: bytes),
               cached.version == 1, cached.files == key.files, cached.stamps == stamps,
               cached.day == start, cached.timeZone == key.timeZone {
                HistoryReadCache.shared.save(cached.result, key: key, stamps: stamps)
                var result = cached.result; result.usedIndex = true
                return MetricSeriesStore.currentGeneration == generation ? result : HealthHistoryResult()
            }
        }
        var result = readUncached(day: day, now: now, generation: generation)
        guard MetricSeriesStore.currentGeneration == generation else { return HealthHistoryResult() }
        if completed, result.issues.isEmpty, let stamps, stamps == (try? files.map { try HistoryReadCache.Stamp.read($0) }) {
            let disk = HistoryReadCache.Disk(files: key.files, stamps: stamps, day: start, timeZone: key.timeZone, result: result)
            let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
            do { try MetricSeriesStore.writeHistoryIndex(encoder.encode(disk), to: cacheFile, generation: generation) }
            catch { result.issues.append("historyIndexWriteFailed") }
            if result.issues.isEmpty { HistoryReadCache.shared.save(result, key: key, stamps: stamps) }
        }
        return MetricSeriesStore.currentGeneration == generation ? result : HealthHistoryResult()
    }

    private func readUncached(day: Date, now: Date, generation: UInt64) -> HealthHistoryResult {
        var result = HealthHistoryResult()
        do {
            result.series = try charts?.loadChecked(day: day) ?? [:]
            if result.series.isEmpty { result.series = try legacyCharts?.loadChecked(day: day) ?? [:] }
        }
        catch { result.issues.append("chartReadFailed") }
        let file = telemetry.appendingPathComponent(GarminHealthMetrics.calendarDate(day) + ".jsonl")
        guard FileManager.default.fileExists(atPath: file.path) else { return MetricSeriesStore.currentGeneration == generation ? result : HealthHistoryResult() }
        let signature = try? Self.signature(file)
        let indexURL = telemetry.appendingPathComponent("Index").appendingPathComponent(GarminHealthMetrics.calendarDate(day) + ".json")
        let cached = (try? Data(contentsOf: indexURL)).flatMap { try? JSONDecoder().decode(DayIndex.self, from: $0) }
        let localSeries: [MetricDaySeries]
        if let cached, cached.schemaVersion == 2, cached.signature == signature, cached.timeZone == TimeZone.current.identifier, cached.day == Calendar.current.startOfDay(for: day) {
            localSeries = cached.series; result.issues += cached.issues; result.usedIndex = true
        } else {
            var minutes: [MetricKind: [Int: MetricSeriesPoint]] = [:]
            var issues: [String] = []
            do {
                try Self.samples(file: file, onInvalid: { if !issues.contains("invalidTelemetryRecord") { issues.append("invalidTelemetryRecord") } }) { sample in
                    guard sample.kind.acceptsLiveTimeline, Calendar.current.isDate(sample.timestamp, inSameDayAs: day) else { return }
                    let key = Int(sample.timestamp.timeIntervalSince1970 / 60)
                    if minutes[sample.kind]?[key]?.timestamp ?? .distantPast <= sample.timestamp {
                        minutes[sample.kind, default: [:]][key] = .init(timestamp: sample.timestamp, value: sample.value, origin: .watch)
                    }
                }
            } catch { issues.append("telemetryReadFailed") }
            localSeries = minutes.map { kind, points in
                MetricDaySeries(kind: kind, day: Calendar.current.startOfDay(for: day),
                    points: points.values.sorted { $0.timestamp < $1.timestamp }, source: "Mac 接收的手表读数 · 每分钟最近一次",
                    refreshedAt: points.values.map(\.timestamp).max() ?? day)
            }
            result.issues += issues
            // Only completed historical days are indexed: the active journal changes
            // every second and would otherwise create continuous index writes.
            if !Calendar.current.isDate(day, inSameDayAs: now), let signature,
               signature == (try? Self.signature(file)), !issues.contains("telemetryReadFailed") {
                do { try MetricSeriesStore.writeHistoryIndex(JSONEncoder().encode(DayIndex(signature: signature, timeZone: TimeZone.current.identifier, day: Calendar.current.startOfDay(for: day), series: localSeries, issues: issues)), to: indexURL, generation: generation) }
                catch { result.issues.append("historyIndexWriteFailed") }
            }
        }
        for var local in localSeries {
            local.points.removeAll { $0.timestamp > now }
            result.series[local.kind] = result.series[local.kind].map { $0.merging(local) } ?? local
        }
        result.issues = Array(Set(result.issues)).sorted()
        return MetricSeriesStore.currentGeneration == generation ? result : HealthHistoryResult()
    }

    private typealias FileSignature = HistoryReadCache.Stamp
    private struct DayIndex: Codable {
        var schemaVersion = 2
        var signature: FileSignature
        var timeZone: String
        var day: Date
        var series: [MetricDaySeries]
        var issues: [String]
    }
    private static func signature(_ file: URL) throws -> FileSignature {
        guard let stamp = try HistoryReadCache.Stamp.read(file) else { throw CocoaError(.fileReadCorruptFile) }
        return stamp
    }

    /// Streaming parser shared with original-resolution CSV export. A truncated last
    /// record is reported, while earlier valid records remain readable.
    static func samples(file: URL, onInvalid: () -> Void = {}, body: (MetricSample) throws -> Void) throws {
        guard file.standardizedFileURL == file.resolvingSymlinksInPath().standardizedFileURL else { throw CocoaError(.fileReadNoPermission) }
        let reader = try FileHandle(forReadingFrom: file)
        defer { try? reader.close() }
        // One formatter pair per read: constructing/resetting ICU formatters for
        // every journal row dominated cold queries. No shared mutable formatter.
        let seconds = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // Multiple metrics commonly share the same timestamp. Decode it once per
        // read, with a fixed memory bound even for original-resolution exports.
        var dates: [String: Date] = [:]
        func parseDate(_ stamp: String) -> Date? {
            if let date = dates[stamp] { return date }
            let formatter = stamp.contains(".") ? fractional : seconds
            guard let date = formatter.date(from: stamp) ?? GarminHealthMetrics.gmtDate(stamp) else { return nil }
            if dates.count >= 4096 { dates.removeAll(keepingCapacity: true) }
            dates[stamp] = date
            return date
        }
        func consume(_ line: Data) throws {
            guard !line.isEmpty else { return }
            guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { onInvalid(); return }
            guard (object["origin"] as? String ?? "watch") == "watch" else { return }
            guard let raw = object["kind"] as? String, let kind = MetricKind(rawValue: raw),
                  let stamp = object["timestamp"] as? String, let date = parseDate(stamp),
                  let value = object["value"] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite else { onInvalid(); return }
            guard !kind.isDeviceStatus else { return }
            try body(.init(kind: kind, value: value.doubleValue, source: "watch", timestamp: date, origin: .watch))
        }
        var pending = Data()
        while let chunk = try reader.read(upToCount: 65_536), !chunk.isEmpty {
            pending.append(chunk)
            while let end = pending.firstIndex(of: 10) {
                try consume(pending.subdata(in: pending.startIndex..<end))
                pending.removeSubrange(pending.startIndex...end)
            }
            guard pending.count < 1_000_000 else { throw CocoaError(.fileReadCorruptFile) }
        }
        if !pending.isEmpty { try consume(pending) }
    }
}

/// Read-through cache for complete historical days. Source identity includes nanosecond
/// modification/change times, inode and size; replacement, compaction and deletion
/// invalidate immediately. No account data crosses chart/telemetry directory keys.
private final class HistoryReadCache {
    static let shared = HistoryReadCache()
    struct Key: Hashable {
        var files: [String]
        var day: Date
        var timeZone: String
        var generation: UInt64
    }
    struct Stamp: Codable, Equatable {
        var inode: UInt64
        var bytes: Int64
        var modifiedSeconds: Int64
        var modifiedNanos: Int64
        var changedSeconds: Int64
        var changedNanos: Int64
        static func read(_ file: URL) throws -> Self? {
            guard file.standardizedFileURL == file.resolvingSymlinksInPath().standardizedFileURL else { throw CocoaError(.fileReadNoPermission) }
            var info = stat()
            guard lstat(file.path, &info) == 0 else {
                if errno == ENOENT { return nil }
                throw CocoaError(.fileReadUnknown)
            }
            guard info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadNoPermission) }
            return Self(inode: info.st_ino, bytes: info.st_size,
                modifiedSeconds: Int64(info.st_mtimespec.tv_sec), modifiedNanos: Int64(info.st_mtimespec.tv_nsec),
                changedSeconds: Int64(info.st_ctimespec.tv_sec), changedNanos: Int64(info.st_ctimespec.tv_nsec))
        }
    }
    struct Disk: Codable {
        var version = 1
        var files: [String]
        var stamps: [Stamp?]
        var day: Date
        var timeZone: String
        var result: HealthHistoryResult
    }
    private let lock = NSLock()
    private var entries: [Key: ([Stamp?], HealthHistoryResult)] = [:]
    private var order: [Key] = []
    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        entries.removeAll(); order.removeAll()
    }
    func load(_ key: Key, stamps: [Stamp?]) -> HealthHistoryResult? {
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[key], entry.0 == stamps else { return nil }
        order.removeAll { $0 == key }; order.append(key)
        return entry.1
    }
    func save(_ result: HealthHistoryResult, key: Key, stamps: [Stamp?]) {
        lock.lock(); defer { lock.unlock() }
        entries = entries.filter { $0.key.generation == key.generation }
        order.removeAll { $0 == key || $0.generation != key.generation }; order.append(key)
        entries[key] = (stamps, result)
        while order.count > 8 { entries.removeValue(forKey: order.removeFirst()) }
    }
}
