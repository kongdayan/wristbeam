import SwiftUI
import AppKit

struct ActivitiesPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var library: ActivityLibrary
    @State private var showDownloads = false
    init(model: AppModel) { self.model = model; library = model.activities }
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            if let id = model.selectedActivityID {
                PulseBackButton(title: "返回运动记录") { model.goBack() }
                ActivityDetailPage(library: model.activities, id: id).id(id)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) { pageTitle; Spacer(minLength: 12); headerActions }
                    VStack(alignment: .leading, spacing: 10) { pageTitle; headerActions }
                }
                ActivityLibraryCard(model: model)
            }
        }.sheet(isPresented: $showDownloads) { ActivityDownloadsView(library: model.activities) }
    }
    private var pageTitle: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(L10n.text("运动记录")).font(PulseTheme.font(size: 24, weight: .semibold))
            Text(L10n.format("已缓存 {0} 条运动", String(library.index.activities.count)))
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).monospacedDigit()
        }
    }
    private var headerActions: some View {
        PulseFlowLayout(spacing: 8) {
            if library.busy { ProgressView().controlSize(.small) }
            Button { library.requestPage(older: false) } label: { Label(L10n.text("刷新"), systemImage: "arrow.clockwise") }
                .disabled(!library.online || library.busy)
            Button { showDownloads = true } label: { Label(L10n.text("下载管理"), systemImage: "arrow.down.circle") }
        }.buttonStyle(PulseButtonStyle())
    }
}

struct ActivityLibraryCard: View {
    @ObservedObject var model: AppModel
    @ObservedObject var library: ActivityLibrary
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(model: AppModel) { self.model = model; library = model.activities }
    private var matching: [GarminActivity] { model.activityBrowsing.matching(library.index.activities) }
    private var page: Int { model.activityBrowsing.validPage(count: matching.count) }
    private var totalPages: Int { max(1, (matching.count + ActivityBrowsingState.pageSize - 1) / ActivityBrowsingState.pageSize) }
    private var pageRangeText: String {
        guard !matching.isEmpty else { return "0" }
        let start = page * ActivityBrowsingState.pageSize + 1
        let end = min((page + 1) * ActivityBrowsingState.pageSize, matching.count)
        return "\(start)–\(end) / \(matching.count)"
    }
    private var visiblePageNumbers: [Int] {
        guard totalPages > 1 else { return [0] }
        if totalPages <= 7 { return Array(0..<totalPages) }
        var pages = Set([0, totalPages - 1, page])
        if page > 0 { pages.insert(page - 1) }
        if page + 1 < totalPages { pages.insert(page + 1) }
        return pages.sorted()
    }
    private var state: ActivityListState {
        .resolve(total: library.index.activities.count, matches: matching.count, busy: library.busy,
            failed: library.statusIsError, cloudEnabled: model.cloudSyncEnabled, online: library.online)
    }
    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(PulseTheme.secondary)
                    TextField(L10n.text("搜索已缓存的运动名称或类型"), text: Binding(get: { model.activityBrowsing.search }, set: {
                        model.activityBrowsing.search = $0; model.activityBrowsing.page = 0
                    })).textFieldStyle(.plain).focused($searchFocused)
                        .accessibilityIdentifier("activity-search")
                    if !model.activityBrowsing.search.isEmpty {
                        Button {
                            model.activityBrowsing.search = ""
                            model.activityBrowsing.page = 0
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(PulseTheme.secondary)
                        }.buttonStyle(.plain).accessibilityLabel(L10n.text("清除搜索"))
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(searchFocused ? PulseTheme.mint.opacity(0.75) : PulseTheme.separator.opacity(0.65), lineWidth: 1).allowsHitTesting(false))
                HStack {
                    Text(L10n.text("打开运动自动加载详情，已下载内容可离线查看。"))
                    Spacer()
                    if let refreshed = library.index.refreshedAt { Text(refreshed, style: .date); Text(refreshed, style: .time) }
                }.font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                if !library.status.isEmpty && !library.index.activities.isEmpty {
                    HStack {
                        PulseNotice(text: library.status, symbol: library.statusIsError ? "exclamationmark.triangle" : "info.circle", warning: library.statusIsError)
                        Spacer()
                        if library.statusIsError { Button(L10n.text("重试")) { reload() }.disabled(!library.online || library.busy) }
                    }.font(PulseTheme.font(size: 12))
                }
                if library.busy {
                    PulseFlowLayout {
                        Text(L10n.text(library.operation)).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                        Button(L10n.text("取消")) { library.cancelRequest() }
                    }
                }
                if state == .content {
                    VStack(spacing: 0) {
                        ForEach(model.activityBrowsing.visible(library.index.activities)) { activity in
                            Button { model.selectActivity(activity.id) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: activity.displaySymbol).font(.title3).foregroundStyle(PulseTheme.mint)
                                        .frame(width: 32, height: 32)
                                        .background(PulseTheme.mint.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(activity.name.isEmpty ? activity.displayType : activity.name).font(PulseTheme.font(size: 14, weight: .medium)).lineLimit(2)
                                        Text(activity.displayStartTime + " · " + activity.displayType).font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                                    }
                                    Spacer()
                                    if let duration = activity.statistics["duration"] { Text(ActivityMetricCatalog.duration(duration)).monospacedDigit() }
                                    if library.hasDetail(activity.id) { Label(L10n.text("已下载"), systemImage: "checkmark.circle.fill").font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.mint) }
                                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(PulseTheme.secondary)
                                }.padding(.vertical, 9).padding(.horizontal, 8)
                            }.buttonStyle(PulseRowButtonStyle()).accessibilityIdentifier("activity-" + activity.id)
                            Divider().opacity(0.6)
                        }
                    }.animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: page)
                    if totalPages > 1 {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                Text(pageRangeText).font(PulseTheme.font(size: 11)).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                                Spacer(minLength: 8)
                                paginationControls
                            }
                            VStack(alignment: .leading, spacing: 10) {
                                Text(pageRangeText).font(PulseTheme.font(size: 11)).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                                paginationControls
                            }
                        }.padding(.top, 4)
                    }
                } else { emptyState }
                if !library.index.activities.isEmpty && !library.index.reachedEnd {
                    HStack {
                        Button(L10n.text("加载更早的摘要")) { library.requestPage(older: true) }.disabled(!library.online || library.busy)
                        Spacer()
                    }
                }
                HStack(spacing: 10) {
                    if state == .content && totalPages <= 1 {
                        Text(pageRangeText).font(PulseTheme.font(size: 11)).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                    }
                    Spacer()
                    Menu {
                        ForEach([0, 15, 30, 60, 180, 360, 1440], id: \.self) { minutes in
                            Button {
                                library.refreshMinutes = minutes
                            } label: {
                                HStack {
                                    Text(minutes == 0 ? L10n.text("关闭") : L10n.format("每 {0} 分钟", String(minutes)))
                                    if library.refreshMinutes == minutes { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(L10n.text("自动刷新摘要"))
                            Text("·")
                            Text(library.refreshMinutes == 0 ? L10n.text("关闭") : L10n.format("每 {0} 分钟", String(library.refreshMinutes)))
                        }
                        .font(PulseTheme.font(size: 11))
                        .foregroundStyle(PulseTheme.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }.padding(.top, 2)
            }.buttonStyle(PulseButtonStyle())
        }.task(id: library.online) {
            if library.online, library.index.refreshedAt == nil { library.requestPage(older: false) }
        }.onChange(of: model.activitySearchRequest) { _ in searchFocused = true }
    }
    private var heading: some View { Label(L10n.text("运动库"), systemImage: "figure.run").font(PulseTheme.font(size: 18, weight: .semibold)) }
    private var paginationControls: some View {
        HStack(spacing: 6) {
            Button(L10n.text("上一页")) { model.activityBrowsing.page = max(0, page - 1) }
                .buttonStyle(PulseButtonStyle(compact: true))
                .disabled(page == 0)
            ForEach(Array(visiblePageNumbers.enumerated()), id: \.offset) { idx, p in
                if idx > 0 && visiblePageNumbers[idx - 1] + 1 < p {
                    Text("…").font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary).padding(.horizontal, 2)
                }
                Button("\(p + 1)") { model.activityBrowsing.page = p }
                    .buttonStyle(PulseButtonStyle(prominent: p == page, compact: true))
                    .monospacedDigit()
                    .accessibilityLabel(L10n.format("第 {0} 页", String(p + 1)))
            }
            Button(L10n.text("下一页")) { model.activityBrowsing.page = min(totalPages - 1, page + 1) }
                .buttonStyle(PulseButtonStyle(compact: true))
                .disabled((page + 1) * ActivityBrowsingState.pageSize >= matching.count)
        }.font(PulseTheme.font(size: 12))
    }
    private var refresh: some View {
        HStack {
            if library.busy { ProgressView().controlSize(.small) }
            Button { reload() } label: { Label(L10n.text("刷新运动摘要"), systemImage: "arrow.clockwise") }.disabled(!library.online || library.busy)
        }
    }
    private func reload() { library.requestPage(older: false) }
    @ViewBuilder private var emptyState: some View {
        switch state {
        case .noMatches:
            PulseEmptyState(title: "没有匹配的运动", detail: "试试其他名称或类型，或清除搜索查看全部缓存。", symbol: "magnifyingglass") {
                Button(L10n.text("清除搜索")) { model.activityBrowsing.search = ""; model.activityBrowsing.page = 0 }
            }
        case .localOnly:
            PulseEmptyState(title: "暂无缓存的运动摘要", detail: "本地原始文件可在同步记录中查看和导出。浏览云端运动历史可连接设备账号。", symbol: "externaldrive") {
                Button(L10n.text("同步记录")) { model.openSettings(.sync) }
                Button(L10n.text("设备账号")) { model.openSettings(.account) }
            }
        case .signedOut:
            PulseEmptyState(title: "连接账号以浏览运动", detail: "登录设备云账号后，读取运动摘要；详情按需下载。", symbol: "person.crop.circle") {
                Button(L10n.text("连接账户")) { model.openSettings(.account) }
            }
        case .loading:
            PulseEmptyState(title: "正在加载运动数据…", detail: "", symbol: "arrow.clockwise") { ProgressView().controlSize(.small) }
        case .failed:
            PulseEmptyState(title: "运动记录加载失败", detail: library.status, symbol: "exclamationmark.triangle") {
                Button(L10n.text("重试")) { reload() }.disabled(!library.online || library.busy)
            }
        case .empty:
            PulseEmptyState(title: "暂无运动记录", detail: "刷新运动摘要，或先保存一条运动并同步到设备云端。", symbol: "figure.run") {
                Button(L10n.text("刷新运动摘要")) { reload() }.disabled(!library.online || library.busy)
                Button(L10n.text("同步记录")) { model.openSettings(.sync) }
            }
        case .content: EmptyView()
        }
    }
}

struct ActivityDetailPage: View {
    @ObservedObject var library: ActivityLibrary
    let id: String
    @State private var exportStatus = ""
    @State private var exporting = false
    @State private var loading = false
    @State private var exportTask: Task<Void, Never>?
    @State private var exportFailed = false
    @State private var window: NSWindow?
    private var summary: GarminActivity? { library.index.activities.first { $0.id == id } }
    @State private var cached: GarminActivityDetail?
    @State private var cachedRevision = -1
    private var detail: GarminActivityDetail? { cachedRevision == library.cacheRevision ? cached : nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let summary {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top) { title(summary); Spacer(); actions }
                    VStack(alignment: .leading, spacing: 12) { title(summary); actions }
                }
                if loading || library.busy || exporting {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(L10n.text(exporting ? "正在准备导出文件…" : "正在加载运动数据…"))
                        Spacer()
                        if exporting { Button(L10n.text("取消")) { exportTask?.cancel(); library.cancelRequest() } }
                    }
                        .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                }
                if !library.status.isEmpty { PulseNotice(text: library.status, symbol: library.statusIsError ? "exclamationmark.triangle" : "checkmark.circle", warning: library.statusIsError) }
                if !exportStatus.isEmpty { PulseNotice(text: exportStatus, symbol: exportFailed ? "exclamationmark.triangle" : "checkmark.circle", warning: exportFailed) }
                if detail == nil && !loading && !library.busy && !library.online {
                    Text(L10n.text("已保存运动摘要；连接云账号后自动加载详情。"))
                        .foregroundStyle(PulseTheme.secondary)
                }
                ActivityDetailContent(summary: detail?.summary ?? summary, detail: detail)
            } else { Text(L10n.text("尚未下载这条运动的数据")) }
        }
        .background(ActivityWindowReader { window = $0 }.frame(width: 0, height: 0))
        .task(id: library.cacheRevision) { await readCachedDetail() }
        .task(id: library.online) {
            loading = true
            await readCachedDetail()
            await library.openDetail(id)
            await readCachedDetail()
            loading = false
        }
        .onDisappear { exportTask?.cancel() }
    }
    @MainActor private func readCachedDetail() async {
        let revision = library.cacheRevision
        let value = await library.cachedDetail(id)
        guard !Task.isCancelled, revision == library.cacheRevision else { return }
        cached = value; cachedRevision = revision
    }
    private func title(_ summary: GarminActivity) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(summary.name.isEmpty ? summary.displayType : summary.name)
                .font(PulseTheme.font(size: 24, weight: .semibold)).textSelection(.enabled)
            Text(summary.displayStartTime + " · " + summary.displayType)
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
        }
    }
    private var actions: some View {
        PulseFlowLayout {
            Button { Task { await library.downloadDetail(id) } } label: {
                Label(L10n.text("刷新详情"), systemImage: "arrow.clockwise")
            }.disabled(!library.online || library.busy || loading || exporting)
            Menu {
                Button("JSON") { export(nil) }
                ForEach(GarminActivityFormat.allCases) { format in
                    Button(format.label) { export(format) }
                        .disabled(!library.online && !library.formats(id).contains(format.rawValue))
                }
            } label: { Label(L10n.text("导出运动"), systemImage: "square.and.arrow.up") }
                .disabled(library.busy || loading || exporting)
        }.buttonStyle(PulseButtonStyle())
    }
    private func export(_ format: GarminActivityFormat?) {
        guard let window, window.isVisible else { return }
        exporting = true; exportStatus = ""; exportFailed = false
        exportTask = Task { @MainActor in
            defer { exporting = false }
            let panel = ActivityExportPanel.make(id: id, format: format)
            let response = await withCheckedContinuation { continuation in
                panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
            guard response == .OK, let destination = panel.url, !Task.isCancelled else { return }
            do {
                let data: Data
                if let format {
                    guard let url = await library.exportFile(id, format: format), !Task.isCancelled else { return }
                    data = try await Task.detached(priority: .utility) { try Data(contentsOf: url) }.value
                } else { data = try library.exportJSON(id) }
                guard !Task.isCancelled else { return }
                try await Task.detached(priority: .utility) { try data.write(to: destination, options: [.atomic]) }.value
                exportStatus = "已导出运动数据"
            } catch {
                guard !Task.isCancelled else { return }
                exportFailed = true; exportStatus = "无法保存运动数据，请检查可用空间"
            }
        }
    }
}

@MainActor enum ActivityExportPanel {
    static func make(id: String, format: GarminActivityFormat?) -> NSSavePanel {
        let panel = NSSavePanel()
        // Dynamic TCX/GPX UTTypes can make NSSavePanel append the extension twice.
        // The downloaded bytes were already validated; keep the suggested name literal.
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = "WristBeam-activity-" + id + "." + (format?.fileExtension ?? "json")
        panel.canCreateDirectories = true
        return panel
    }
}

/// Resolve the hosting window, including when more than one app window is open.
private struct ActivityWindowReader: NSViewRepresentable {
    let receive: (NSWindow?) -> Void
    func makeNSView(context: Context) -> WindowView { let view = WindowView(); view.receive = receive; return view }
    func updateNSView(_ nsView: WindowView, context: Context) { nsView.receive = receive }
    final class WindowView: NSView {
        var receive: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.receive?(self?.window) }
        }
    }
}
