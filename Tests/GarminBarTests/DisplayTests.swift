import XCTest
@testable import GarminBar

final class DisplayTests: XCTestCase {
    func testAutomaticColumnsScaleThroughFiveAtEachCardSize() {
        for size in PulseCardSize.allCases {
            let minimum = size.minimumWidth
            for count in 1...5 {
                let threshold = Double(count) * minimum + Double(count - 1) * 12
                XCTAssertEqual(MetricLayout.columnCount(width: threshold, minimum: minimum, preferred: 0, spacing: 12), count)
                if count > 1 {
                    XCTAssertEqual(MetricLayout.columnCount(width: threshold - 1, minimum: minimum, preferred: 0, spacing: 12), count - 1)
                }
            }
        }
    }
    func testExplicitFourColumnsFitSpaciousCardsAndReflowWithLargeText() {
        XCTAssertEqual(MetricLayout.columnCount(width: 1100, minimum: PulseCardSize.spacious.minimumWidth, preferred: 4, spacing: 12), 4)
        XCTAssertEqual(MetricLayout.columnCount(width: 1200, minimum: PulseCardSize.spacious.minimumWidth, preferred: 4, spacing: 12), 4)
        XCTAssertEqual(MetricLayout.columnCount(width: 760, minimum: 300, preferred: 4, spacing: 12), 2)
        XCTAssertEqual(MetricLayout.columnCount(width: 1100, minimum: 300 * 1.6, preferred: 4, spacing: 12), 2)
        XCTAssertEqual(MetricLayout.columnCount(width: 1680, minimum: 260, preferred: 2, spacing: 12), 2)
    }

    func testTelemetryRequiresItsOwnNonemptySeriesInsteadOfARelatedTimeline() {
        let day = Calendar.current.startOfDay(for: Date())
        let point = MetricSeriesPoint(timestamp: day, value: 42)
        let solar = MetricDaySeries(kind: .solarIntensity, day: day, points: [point], source: "fixture", refreshedAt: day)
        XCTAssertTrue(MetricLayout.hasTelemetry(kind: .solarIntensity, series: solar))
        XCTAssertFalse(MetricLayout.hasTelemetry(kind: .sunlightMinutes, series: solar))
        XCTAssertFalse(MetricLayout.hasTelemetry(kind: .hrvStatus, series: nil))
        XCTAssertFalse(MetricLayout.hasTelemetry(kind: .heartRate, series: nil))
        let empty = MetricDaySeries(kind: .heartRate, day: day, points: [MetricSeriesPoint(timestamp: day, value: nil)], source: "fixture", refreshedAt: day)
        XCTAssertFalse(MetricLayout.hasTelemetry(kind: .heartRate, series: empty))
    }
    func testUnavailableMetricsStayOutAndSelectionsKeepTheirStableIDs() {
        let available = MetricLayout.available(readings: [.heartRate, .solarIntensity], registered: [.bodyBattery], discovered: [.stress])
        XCTAssertEqual(available, [.heartRate, .solarIntensity])
        XCTAssertFalse(available.contains(.bodyBattery))
        XCTAssertFalse(available.contains(.watchBattery))
        XCTAssertFalse(available.contains(MetricKind(rawValue: "pushes")!))
        XCTAssertEqual(MetricDestination.allCases.map(\.rawValue), ["dashboard", "floating", "menu"])
    }
    func testSummaryLinksOpenRelatedTrendAndNeverAnArbitrarySolarChart() {
        for id in ["daily.restingHeartRate", "daily.lastSevenDaysAvgRestingHeartRate", "daily.minHeartRate", "daily.maxHeartRate"] { XCTAssertEqual(MetricKind(rawValue: id)!.relatedTrend, .heartRate) }
        XCTAssertEqual(MetricKind(rawValue: "daily.bodyBatteryChargedValue")!.relatedTrend, .bodyBattery)
        XCTAssertEqual(MetricKind(rawValue: "daily.maxStressLevel")!.relatedTrend, .stress)
        XCTAssertEqual(MetricKind(rawValue: "daily.dailyStepGoal")!.relatedTrend, .steps)
        XCTAssertNil(MetricKind(rawValue: "daily.sleepingSeconds")!.relatedTrend)
    }
    func testGroupingKeepsEveryMetricExactlyOnce() {
        let grouped = MetricCategory.allCases.flatMap(\.metrics)
        XCTAssertEqual(Set(grouped), Set(MetricKind.allCases.filter { !$0.isDeviceStatus }))
        XCTAssertEqual(grouped.count, MetricKind.allCases.count - 1)
        XCTAssertEqual(MetricKind.solarIntensity.category, .solar)
        XCTAssertEqual(MetricKind(rawValue: "daily.restingHeartRate")!.category, .heart)
        XCTAssertEqual(MetricKind(rawValue: "daily.sleepingSeconds")!.category, .sleep)
    }
    func testCustomOrderRetainsSelectionAndRejectsUnknownOrDuplicateItems() {
        let selection: Set<MetricKind> = [.heartRate, .stress, .steps, .solarIntensity]
        let order = ["solarIntensity", "deleted.metric", "solarIntensity", "bodyBattery", "stress"]
        let result = MetricLayout.ordered(selection: selection, order: order)
        XCTAssertEqual(result, [.solarIntensity, .stress, .heartRate, .steps])
        let moved = MetricLayout.moving(.steps, before: .solarIntensity, in: result)
        XCTAssertEqual(MetricLayout.ordered(selection: selection, order: moved), [.steps, .solarIntensity, .stress, .heartRate])
    }
    func testDashboardSectionsPreserveHighlightsAndEverySelectedMetric() {
        let metrics: [MetricKind] = [.steps, .bodyBattery, .stress, .hrvNight, .heartRate, .solarIntensity]
        let sections = MetricLayout.dashboardSections(metrics)
        XCTAssertEqual(sections.first?.metrics, [.steps, .bodyBattery, .stress])
        XCTAssertEqual(sections.map(\.id), ["focus", "heart", "solar"])
        XCTAssertEqual(sections[1].metrics, [.hrvNight, .heartRate])
        let flattened = sections.flatMap(\.metrics)
        XCTAssertEqual(Set(flattened), Set(metrics))
        XCTAssertEqual(flattened.count, metrics.count)
    }
    func testDashboardSectionsHandleEmptyAndDeviceOnlySelections() {
        XCTAssertTrue(MetricLayout.dashboardSections([]).isEmpty)
        XCTAssertTrue(MetricLayout.dashboardSections([.watchBattery]).isEmpty)
        let sections = MetricLayout.dashboardSections([.heartRate, .watchBattery, .steps])
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections.first?.metrics, [.heartRate, .steps])
    }
    func testIndependentSelectionsPreserveExplicitEmptyAndLegacyFallback() {
        let prefix = "display-test-\(UUID().uuidString)"
        let keys = [prefix + ".dashboard", prefix + ".floating", prefix + ".widget"]
        defer { keys.forEach { AppPreferences.shared.removeObject(forKey: $0) } }
        AppPreferences.shared.set([], forKey: keys[0])
        AppPreferences.shared.set(["steps", "solarIntensity", "unknown"], forKey: keys[1])
        XCTAssertEqual(MetricLayout.selected(keys[0], fallback: [.heartRate]), [])
        XCTAssertEqual(MetricLayout.selected(keys[1], fallback: [.heartRate]), [.steps, .solarIntensity])
        XCTAssertEqual(MetricLayout.selected(keys[2], fallback: [.bodyBattery]), [.bodyBattery])
    }
    func testWatchBatteryIsDeviceStatusWithoutHealthSelectionOrTimeline() {
        XCTAssertTrue(MetricKind.watchBattery.isDeviceStatus)
        XCTAssertNil(MetricKind.watchBattery.timelineKind)
        XCTAssertNil(MetricKind.watchBattery.relatedTrend)
        XCTAssertFalse(MetricKind.watchBattery.acceptsLiveTimeline)
        XCTAssertEqual(MetricLayout.available(readings: [.heartRate, .watchBattery], registered: [.watchBattery], discovered: [.watchBattery]), [.heartRate])
        XCTAssertEqual(MetricLayout.ordered(selection: [.watchBattery, .heartRate], order: ["watchBattery", "heartRate"]), [.heartRate])
        let key = "battery-selection-\(UUID().uuidString)"
        defer { AppPreferences.shared.removeObject(forKey: key) }
        XCTAssertEqual(MetricLayout.selected(key, fallback: [.watchBattery, .bodyBattery]), [.bodyBattery])
        AppPreferences.shared.set(["watchBattery", "steps"], forKey: key)
        XCTAssertEqual(MetricLayout.selected(key, fallback: []), [.steps])
    }
}
