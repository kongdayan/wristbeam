import Foundation
import AppKit
import UniformTypeIdentifiers

@MainActor extension AppModel {
    var historyReader: HealthHistoryReader {
        let digest = AppPreferences.shared.string(forKey: "health.legacy.china") ?? ""
        let legacy = cloud.region == .china && !seriesOwner.isEmpty && HealthAccountScope.valid(digest) ?
            MetricSeriesStore(directory: AppPaths.directory("Charts").appendingPathComponent(digest)) : nil
        return HealthHistoryReader(telemetry: AppPaths.directory("Telemetry"), charts: seriesStore, legacyCharts: legacy)
    }
    func reconcileHealthScope() {
        let owner = HealthAccountScope.resolve(region: cloud.region, accountGUID: cloud.accountGUID,
            networkEnabled: cloud.networkEnabled, signedOut: AppPreferences.shared.bool(forKey: "\(cloud.region.preferencePrefix).signedOut"), preferences: .shared)
        guard seriesOwner != owner else { return }
        developer.accountChanged()
        hrvReport = nil; hrvRequestID = UUID(); hrvLoading = false; hrvStatusMessage = ""; hrvMessageDay = nil
        hrvStore = owner.isEmpty ? nil : GarminHRVStore(file: AppPaths.directory("HRV").appendingPathComponent(owner + ".json"))
        dailySummaryReport = nil; dailySummaryRequestID = UUID(); dailySummaryLoading = false
        dailySummaryStore = owner.isEmpty ? nil : DailySummaryStore(file: AppPaths.directory("DailySummaries").appendingPathComponent(owner + ".json"))
        seriesOwner = owner; seriesDays = [:]; loadedHistoryDays = []; historyReadIssues = [:]
        pendingChartSaves = [:]; chartSaveRevisions = [:]; metricSyncedAt = [:]; seriesNotes = [:]; lastSeriesRefresh = [:]; lastHealthRefresh = .distantPast
        metrics = metrics.filter { $0.value.origin == .watch }; metricNotes = [:]
        for sample in LatestMetricsSnapshot.load(file: AppPaths.directory("Charts").appendingPathComponent("Latest.bplist"), owner: owner) where metrics[sample.kind] == nil {
            metrics[sample.kind] = sample
        }
        seriesStore = owner.isEmpty ? nil : MetricSeriesStore(directory: AppPaths.directory("Charts").appendingPathComponent(owner))
        restoreSeries(day: Date())
        if let store = hrvStore {
            Task {
                let cached = await Task.detached(priority: .utility) { store.load() }.value
                guard seriesOwner == owner, let cached else { return }
                applyHRV(cached)
            }
        }
        if let store = dailySummaryStore {
            Task {
                let cached = await Task.detached(priority: .utility) { store.load() }.value
                guard seriesOwner == owner, let cached else { return }
                dailySummaryReport = cached
            }
        }
    }
    func loadDailySummaries(days count: Int = 28, force: Bool = false) async {
        guard !preview, cloudSyncEnabled, cloud.isAuthenticated else { return }
        let owner = seriesOwner, requestID = UUID()
        dailySummaryRequestID = requestID
        dailySummaryLoading = true
        defer { if dailySummaryRequestID == requestID { dailySummaryLoading = false } }
        let skipping = force ? Set<String>() : (dailySummaryReport?.cachedPastDates() ?? [])
        let fetched = await cloud.dailySummaries(days: count, skipping: skipping)
        guard seriesOwner == owner, dailySummaryRequestID == requestID, !Task.isCancelled else { return }
        guard !fetched.isEmpty else { return }
        var report = dailySummaryReport ?? DailySummaryReport()
        for (day, samples) in fetched { report.merge(day: day, samples: samples) }
        dailySummaryReport = report
        dailySummaryStore?.save(report)
    }
    func series(for kind: MetricKind, day: Date? = nil) -> MetricDaySeries? {
        if kind.isOvernightHRV { return hrvReport?.trend(kind) }
        guard let canonical = kind.timelineKind else { return nil }
        return seriesDays[GarminHealthMetrics.calendarDate(day ?? now)]?[canonical]
    }
    func mergeSeries(_ incoming: [MetricKind: MetricDaySeries], day: Date) {
        let key = GarminHealthMetrics.calendarDate(day)
        var collection = seriesDays[key] ?? [:]
        for (kind, series) in incoming where !kind.isDeviceStatus { collection[kind] = collection[kind].map { $0.merging(series) } ?? series }
        seriesDays[key] = collection
        // Bound memory without deleting stored history. Requested dates reload.
        if seriesDays.count > 10, let oldest = seriesDays.keys.sorted().first(where: { $0 != key }) {
            seriesDays.removeValue(forKey: oldest); loadedHistoryDays.remove(oldest)
        }
    }
    func restoreSeries(day: Date) {
        guard !isClearingReadingHistory else { return }
        let store = seriesStore, reader = historyReader, generation = localHistoryGeneration
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .utility) { reader.read(day: day) }.value
            guard let self, self.seriesStore === store, self.localHistoryGeneration == generation else { return }
            self.mergeSeries(result.series, day: day)
            let key = GarminHealthMetrics.calendarDate(day)
            self.loadedHistoryDays.insert(key)
            self.historyReadIssues[key] = result.issues
            self.storageIssues.subtract(["chartReadFailed", "invalidTelemetryRecord", "telemetryReadFailed", "historyIndexWriteFailed"])
            self.storageIssues.formUnion(self.historyReadIssues.values.flatMap { $0 })
        }
    }
    func saveSeries(_ collection: [MetricKind: MetricDaySeries], day: Date) async {
        guard !isClearingReadingHistory, let store = seriesStore else { return }
        let generation = MetricSeriesStore.currentGeneration
        let historyGeneration = localHistoryGeneration
        let key = GarminHealthMetrics.calendarDate(day)
        pendingChartSaves[key] = collection
        let revision = (chartSaveRevisions[key] ?? 0) + 1
        chartSaveRevisions[key] = revision
        let saved = await Task.detached(priority: .utility) { () -> Bool in
            for _ in 0..<3 {
                do { try store.saveChecked(collection, day: day, revision: revision, generation: generation); return true } catch { }
            }
            return false
        }.value
        guard localHistoryGeneration == historyGeneration, seriesStore === store, chartSaveRevisions[key] == revision else { return }
        if saved { pendingChartSaves.removeValue(forKey: key); if pendingChartSaves.isEmpty { storageIssues.remove("chartWriteFailed") } }
        else { storageIssues.insert("chartWriteFailed") }
    }
    func retryLocalStorage() {
        journal.retry()
        Task {
            for (key, values) in pendingChartSaves { if let day = GarminHRV.date(key) { await saveSeries(values, day: day) } }
            for key in historyReadIssues.keys { if let day = GarminHRV.date(key) { restoreSeries(day: day) } }
            restoreSeries(day: detailDay)
            await retryReceivedFiles()
            refreshLocalDataSummary()
        }
    }
    func retryReceivedFiles() async {
        let region = cloud.region, owner = cloud.accountGUID
        let root = region.receiveDirectory(root: AppPaths.directory("Received"))
        do {
            let files = try await Task.detached(priority: .utility) { try GFDIFileArchive.pendingFiles(root: root) }.value
            guard cloud.region == region, cloud.accountGUID == owner else { return }
            for (url, metadata) in files where metadata.dataType == 128 && metadata.deviceID > 0 {
                try uploads.enqueue(fileURL: url, deviceID: String(metadata.deviceID), dataType: GarminDataType(fitSubtype: UInt8(clamping: metadata.subtype)))
            }
            storageIssues.remove("fileQueueWriteFailed")
        } catch { storageIssues.insert("fileQueueWriteFailed") }
    }
    func refreshSeries(day: Date, force: Bool = false) async {
        guard !isClearingReadingHistory else { return }
        let generation = localHistoryGeneration
        let key = GarminHealthMetrics.calendarDate(day)
        if !preview, force || !loadedHistoryDays.contains(key) { restoreSeries(day: day) }
        guard !preview, cloudSyncEnabled, cloud.isAuthenticated, !loadingSeriesDays.contains(key),
              force || Date().timeIntervalSince(lastSeriesRefresh[key] ?? .distantPast) >= Double(max(1, metricRefreshInterval)) * 60 else { return }
        let device = watchUnitID.isEmpty ? cloud.deviceId : watchUnitID
        guard !device.isEmpty, cloud.devices.contains(where: { $0.id == device }) else { return }
        if seriesDays[key] == nil { restoreSeries(day: day) }
        let owner = seriesOwner
        loadingSeriesDays.insert(key); lastSeriesRefresh[key] = Date()
        defer { loadingSeriesDays.remove(key) }
        let snapshot = await cloud.dailySeries(deviceID: device, day: day)
        guard seriesOwner == owner, localHistoryGeneration == generation else { return }
        mergeSeries(snapshot.series, day: day)
        seriesNotes[key] = snapshot.notes
        seriesStatus = snapshot.detail
        if let collection = seriesDays[key] { await saveSeries(collection, day: day) }
        if Calendar.current.isDateInToday(day) {
            for series in snapshot.series.values where series.kind.definition.dailyKey == nil {
                if let latest = series.latest, let value = latest.value, !["floors", "pushes"].contains(series.kind.rawValue) {
                    receive(MetricSample(kind: series.kind, value: value, source: "\(cloud.region.title) · 最近同步读数", timestamp: latest.timestamp, origin: .cloud))
                }
            }
        }
    }

    func clearLocalReadingHistory() async throws -> Int64 {
        guard !preview else { throw LocalStorageMaintenance.Failure.busy }
        return try await performLocalReadingHistoryClear { try LocalStorageMaintenance.clearReadingHistory(root:$0) }
    }
    /// State commits only after disk maintenance succeeds. Injectable disk work
    /// also lets the isolated native harness exercise failure without user data.
    func performLocalReadingHistoryClear(_ mutation: @escaping (URL) throws -> Int64) async throws -> Int64 {
        guard !hasActiveFileOperations else { throw LocalStorageMaintenance.Failure.busy }
        isMaintainingLocalStorage = true; isClearingReadingHistory = true; uploads.storageMaintenanceActive = true
        localHistoryGeneration = UUID()
        let root = AppPaths.root
        defer {
            isClearingReadingHistory = false; isMaintainingLocalStorage = false; uploads.storageMaintenanceActive = false
            restoreSeries(day:now); refreshLocalDataSummary()
        }
        let bytes = try await journal.withExclusiveMutation {
            try MetricSeriesStore.clearingHistory { try mutation(root) }
        }
        history = [:]; seriesDays = [:]; loadedHistoryDays = []; historyReadIssues = [:]
        pendingChartSaves = [:]; chartSaveRevisions = [:]; lastSeriesRefresh = [:]; seriesNotes = [:]
        // Reset revisions only on success; failure keeps the original store and retry data.
        seriesStore = seriesOwner.isEmpty ? nil : MetricSeriesStore(directory:root.appendingPathComponent("Charts").appendingPathComponent(seriesOwner))
        return bytes
    }
    func refreshLocalDataSummary() {
        guard !preview, !isReadingLocalStorage else { return }
        isReadingLocalStorage = true
        let root = AppPaths.root
        Task {
            defer { isReadingLocalStorage = false }
            let summary = await Task.detached(priority: .utility) { LocalDataArchive.summary(root: root) }.value
            self.localDataSummary = summary
        }
    }
    func uploadStoredFiles() {
        guard cloudSyncEnabled, cloud.isAuthenticated, !preview else { openSettings(.account); return }
        Task { await uploads.syncNow(force: true) }
    }
    func exportLocalData() {
        guard !preview, !isExportingLocalData, !isMaintainingLocalStorage else { return }
        let panel = NSSavePanel(); panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "WristBeam-Local-Data.zip"
        panel.prompt = L10n.text("导出暂存数据")
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        isExportingLocalData = true; localExportStatus = "正在导出暂存数据"
        let root = AppPaths.root
        Task {
            defer { isExportingLocalData = false }
            do {
                try await Task.detached(priority: .utility) { try LocalDataArchive.export(root: root, to: destination) }.value
                localExportStatus = "暂存数据已导出"
            } catch { localExportStatus = "导出未完成，原始数据保留" }
        }
    }
}
