import Foundation
import XCTest
@testable import GarminBar

private final class PerformanceHTTP: URLProtocol {
    private static let lock = NSLock()
    private static var active = 0
    private static var maximum = 0
    private static var paths: [String] = []
    private static var failHealth = false
    private let workLock = NSLock()
    private var work: DispatchWorkItem?
    static func reset(failHealth: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        active = 0; maximum = 0; paths = []; self.failHealth = failHealth
    }
    static var peak: Int { lock.lock(); defer { lock.unlock() }; return maximum }
    static var requests: [String] { lock.lock(); defer { lock.unlock() }; return paths }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.active += 1; Self.maximum = max(Self.maximum, Self.active); Self.paths.append(request.url!.path)
        let fail = Self.failHealth
        Self.lock.unlock()
        let item = DispatchWorkItem { [self] in
            workLock.lock()
            guard work != nil else { workLock.unlock(); return }
            work = nil; workLock.unlock()
            Self.lock.lock(); Self.active -= 1; Self.lock.unlock()
            let url = request.url!, path = url.path
            let date = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "calendarDate" }?.value ?? GarminHealthMetrics.calendarDate(Date())
            let body: String
            if path.contains("socialProfile") { body = #"{"garminGUID":"synthetic-performance","displayName":"Synthetic"}"# }
            else if path.contains("deviceregistration") { body = #"[{"unitId":42,"displayName":"Synthetic watch"}]"# }
            else if path.contains("usersummary") { body = "{\"calendarDate\":\"\(date)\",\"totalSteps\":5000}" }
            else { body = "[]" }
            let status = fail && (path.contains("usersummary") || path.contains("solar") || path.contains("hrv")) ? 503 : path.contains("hrv") ? 204 : 200
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        workLock.lock(); work = item; workLock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.02, execute: item)
    }
    override func stopLoading() {
        workLock.lock(); defer { workLock.unlock() }
        if let work {
            work.cancel(); self.work = nil
            Self.lock.lock(); Self.active -= 1; Self.lock.unlock()
        }
    }
}

@MainActor final class PerformanceCloudTests: XCTestCase {
    private func fixture(_ root: URL, domain: String) async throws -> (GarminChinaCloud, URLSession) {
        PerformanceHTTP.reset()
        let file = root.appendingPathComponent("auth.json")
        let token = GarminOAuthToken(accessToken: "synthetic", refreshToken: "synthetic", clientID: "SYNTHETIC", expiresAt: Date().addingTimeInterval(3600), refreshExpiresAt: nil, scopes: [])
        try GarminPrivateFile.write(JSONEncoder().encode(token), to: file)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [PerformanceHTTP.self]
        let session = URLSession(configuration: config)
        let cloud = GarminChinaCloud(storageURL: file, session: session, automaticallyRestore: false, preferences: AppPreferences(domain: domain))
        await cloud.refreshAccount()
        XCTAssertTrue(cloud.isAuthenticated)
        PerformanceHTTP.reset()
        return (cloud, session)
    }
    func testHealthStartsIndependentRequestsTogetherAndKeepsAggregateTime() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), domain = "wristbeam.perf-cloud.\(UUID().uuidString)"
        let (cloud, session) = try await fixture(root, domain: domain)
        defer { cloud.setNetworkEnabled(false); session.invalidateAndCancel(); try? FileManager.default.removeItem(at: root); UserDefaults.standard.removePersistentDomain(forName: domain) }
        let result = await cloud.healthMetrics(deviceID: "42")
        XCTAssertEqual(PerformanceHTTP.peak, 3)
        XCTAssertEqual(PerformanceHTTP.requests.count, 4)
        XCTAssertEqual(result.samples.first { $0.kind == .steps }?.timestampIsMeasurement, false)
    }
    func testHealthErrorPriorityIsStableDespiteConcurrentCompletion() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), domain = "wristbeam.perf-cloud.\(UUID().uuidString)"
        let (cloud, session) = try await fixture(root, domain: domain)
        defer { cloud.setNetworkEnabled(false); session.invalidateAndCancel(); try? FileManager.default.removeItem(at: root); UserDefaults.standard.removePersistentDomain(forName: domain) }
        PerformanceHTTP.reset(failHealth: true)
        let result = await cloud.healthMetrics(deviceID: "42")
        XCTAssertTrue(result.detail.hasPrefix("今日指标读取未完成："))
        XCTAssertEqual(result.notes[.solarIntensity], "太阳能记录暂不可用")
    }
    func testSeriesSharesSixRequestBudgetWithSolar() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), domain = "wristbeam.perf-cloud.\(UUID().uuidString)"
        let (cloud, session) = try await fixture(root, domain: domain)
        defer { cloud.setNetworkEnabled(false); session.invalidateAndCancel(); try? FileManager.default.removeItem(at: root); UserDefaults.standard.removePersistentDomain(forName: domain) }
        _ = await cloud.dailySeries(deviceID: "42", day: Date())
        XCTAssertEqual(PerformanceHTTP.peak, 6); XCTAssertEqual(PerformanceHTTP.requests.count, 8)
    }
    func testBackfillPoolSkipsCachedDaysAndKeepsNewestFirst() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), domain = "wristbeam.perf-cloud.\(UUID().uuidString)"
        let (cloud, session) = try await fixture(root, domain: domain)
        defer { cloud.setNetworkEnabled(false); session.invalidateAndCancel(); try? FileManager.default.removeItem(at: root); UserDefaults.standard.removePersistentDomain(forName: domain) }
        let today = Calendar.current.startOfDay(for: Date())
        let cached = Set((0..<10).map { GarminHealthMetrics.calendarDate(Calendar.current.date(byAdding: .day, value: -$0, to: today)!) })
        let result = await cloud.dailySummaries(days: 28, skipping: cached, endingAt: today)
        XCTAssertEqual(PerformanceHTTP.peak, 6); XCTAssertEqual(result.count, 20)
        XCTAssertEqual(result.map { $0.0 }, result.map { $0.0 }.sorted(by: >))
        XCTAssertEqual(result.first?.0, today)
    }
    func testAccountChangeDiscardsBackfillAndDoesNotRefillPool() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), domain = "wristbeam.perf-cloud.\(UUID().uuidString)"
        let (cloud, session) = try await fixture(root, domain: domain)
        defer { cloud.setNetworkEnabled(false); session.invalidateAndCancel(); try? FileManager.default.removeItem(at: root); UserDefaults.standard.removePersistentDomain(forName: domain) }
        let task = Task { await cloud.dailySummaries(days: 28, skipping: []) }
        while PerformanceHTTP.requests.count < 6 { await Task.yield() }
        cloud.logout()
        let result = await task.value
        XCTAssertTrue(result.isEmpty); XCTAssertEqual(PerformanceHTTP.requests.count, 6)
    }
}
