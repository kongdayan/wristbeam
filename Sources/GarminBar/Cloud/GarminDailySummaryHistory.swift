import Foundation

struct DailyMetricPoint: Identifiable, Equatable {
    let day: Date
    let value: Double
    var id: Date { day }
}

struct DailySummaryDay: Codable, Equatable, Identifiable {
    let date: String
    let day: Date
    var values: [String: Double]
    var id: String { date }
}

struct DailySummaryReport: Codable, Equatable {
    var days: [String: DailySummaryDay] = [:]
    var refreshedAt: Date = Date()

    mutating func merge(day: Date, samples: [MetricSample]) {
        let start = Calendar.current.startOfDay(for: day)
        let key = GarminHealthMetrics.calendarDate(start)
        var entry = days[key] ?? DailySummaryDay(date: key, day: start, values: [:])
        for sample in samples where !sample.kind.isDeviceStatus && !sample.kind.isOvernightHRV && sample.value.isFinite {
            entry.values[sample.kind.rawValue] = sample.value
        }
        if !entry.values.isEmpty {
            days[key] = entry
        }
        if days.count > 90 {
            let overflow = days.keys.sorted().prefix(days.count - 90)
            for old in overflow { days.removeValue(forKey: old) }
        }
        refreshedAt = Date()
    }

    func points(for kind: MetricKind, range: Int, endingAt endDate: Date = Date()) -> [DailyMetricPoint] {
        let end = Calendar.current.startOfDay(for: endDate)
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -(max(1, range) - 1), to: end) else { return [] }
        return days.values
            .filter { $0.day >= cutoff && $0.day <= end }
            .sorted { $0.day < $1.day }
            .compactMap { entry in
                guard let v = entry.values[kind.rawValue], v.isFinite else { return nil }
                return DailyMetricPoint(day: entry.day, value: v)
            }
    }

    func cachedPastDates(before today: Date = Date()) -> Set<String> {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: today)) ?? today
        return Set(days.values.filter { $0.day < yesterday && !$0.values.isEmpty }.map(\.date))
    }
}

final class DailySummaryStore {
    private let file: URL
    init(file: URL) { self.file = file }
    func load() -> DailySummaryReport? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(DailySummaryReport.self, from: data)
    }
    func save(_ report: DailySummaryReport) {
        if let data = try? JSONEncoder().encode(report) {
            try? GarminPrivateFile.write(data, to: file)
        }
    }
}
