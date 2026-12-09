import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct PulseLayoutBoundsKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

struct SettingsRootView: View {
    @ObservedObject var model: AppModel
    var onLayout: (([String: CGRect]) -> Void)? = nil
    @State private var columns: NavigationSplitViewVisibility = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "waveform.path.ecg")
                        .font(PulseTheme.font(size: 16, weight: .semibold))
                        .foregroundStyle(PulseTheme.mint)
                        .frame(width: 28, height: 28)
                        .background(PulseTheme.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(L10n.text("腕映"))
                        .font(PulseTheme.font(size: 16, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("app-brand")
                        .background { if onLayout != nil { recordBounds("app-brand") } }
                    Spacer(minLength: 4)
                    Button { model.onShowMenu?() } label: {
                        Image(systemName: "menubar.rectangle")
                            .font(PulseTheme.font(size: 13, weight: .medium))
                            .foregroundStyle(PulseTheme.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PulseRowButtonStyle())
                    .help(L10n.text("打开菜单栏"))
                    .accessibilityLabel(L10n.text("打开菜单栏"))
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 2)
                sidebarNavigation
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationSplitViewColumnWidth(min: 196 * sidebarScale, ideal: 216 * sidebarScale, max: 280)
        } detail: {
            ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
                    if let kind = model.detailMetric {
                        if kind.isOvernightHRV { HRVDetailView(model: model, kind: kind) } else { MetricDetailView(model: model, kind: kind) }
                    } else {
                    if model.page != .overview && model.page != .activities { pageHeader }
                    switch model.page {
                    case .overview: OverviewPage(model: model, onLayout: onLayout)
                    case .activities: ActivitiesPage(model: model)
                    case .connectIQ: ConnectIQPage(model: model)
                    case .watch, .account: DevicePage(model: model)
                    case .sync: SyncPage(model: model)
                    case .settings, .appearance, .metricSelection, .refresh, .developer, .updates, .about:
                        PreferencesPage(model: model)
                    }
                    }
                }.id("settings-top").frame(maxWidth: contentMaximumWidth, alignment: .leading)
                    .background { if onLayout != nil { recordBounds("page-content") } }
                    .padding(PulseLayout.pageInset)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.page)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.detailMetric)
                    .background(ScrollPositionKeeper(positions: model.scrollPositions, key: model.mainScrollKey))
            }.id(model.mainScrollKey)
            .onChange(of: model.activityBrowsing) { _ in
                if model.page == .activities && model.selectedActivityID == nil { scroll.scrollTo("settings-top", anchor: .top) }
            }
            }
        }.navigationSplitViewStyle(.balanced).id(model.language).background(PulseTheme.background).foregroundStyle(.primary)
            .onChange(of: model.page) { page in if page.isSettings { columns = .all } }
            .font(PulseTheme.font(size: 13)).controlSize(.regular).buttonStyle(PulseButtonStyle()).tint(PulseTheme.mint)
            .preferredColorScheme(model.preferredColorScheme)
            .environment(\.locale, L10n.locale)
            .sheet(isPresented: $model.showLogin) { LoginSheet(model: model) }
            .coordinateSpace(name: "wristbeam-main-content")
            .onPreferenceChange(PulseLayoutBoundsKey.self) { onLayout?($0) }
    }
    private var contentMaximumWidth: CGFloat {
        if model.detailMetric != nil { return PulseLayout.dashboardMaximumWidth }
        if model.page == .overview || model.page == .connectIQ || model.page == .activities { return PulseLayout.dashboardMaximumWidth }
        return PulseLayout.contentMaximumWidth
    }
    private var sidebarNavigation: some View {
        ScrollViewReader { sidebar in
            List(selection: Binding<AppPage?>(get: { selectedSidebarPage }, set: { if let page = $0 { model.openSettings(page) } })) {
                Section {
                    ForEach(AppPage.navigationPages) { page in sidebarPage(page) }
                }
                Section {
                    sidebarPage(.settings)
                }
                if model.page.isSettings {
                    Section(L10n.text("设置")) {
                        ForEach(AppPage.settingsPages.filter { $0 != .settings }) { page in sidebarPage(page) }
                    }
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden).tint(Color.accentColor)
                .environment(\.defaultMinListRowHeight, 36)
                .background { if onLayout != nil { recordBounds("sidebar-list") } }
                .task(id: "\(selectedSidebarPage.id):\(model.fontScale)") {
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    sidebar.scrollTo(selectedSidebarPage.id, anchor: .center)
                }
        }
    }
    private var selectedSidebarPage: AppPage { model.page == .account ? .watch : model.page }
    private func sidebarPage(_ page: AppPage) -> some View {
        let title = page == .settings ? L10n.text("常规设置") : page.title
        return HStack(spacing: 9) {
            Image(systemName: page.symbol).frame(width: 18).accessibilityHidden(true)
            Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.font(PulseTheme.font(size: 12)).padding(.vertical, 4).tag(page).id(page.id)
            .help(title).accessibilityElement(children: .combine)
            .background { if onLayout != nil && selectedSidebarPage == page { recordBounds("sidebar-selection") } }
    }
    private var sidebarScale: CGFloat { CGFloat(max(1, min(1.25, model.fontScale / 1.15))) }
    private func sidebarAction(_ title: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18)
            Text(L10n.text(title)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
    }
    private var pageHeader: some View {
        Text(L10n.text(model.page == .settings ? "常规设置" : model.page.title))
            .font(PulseTheme.font(size: 24, weight: .semibold))
            .accessibilityIdentifier("page-title")
            .background { if onLayout != nil { recordBounds("page-title") } }
    }
    private func recordBounds(_ identifier: String) -> some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .named("wristbeam-main-content"))
            Color.clear.preference(key: PulseLayoutBoundsKey.self, value: [identifier: frame])
        }
    }
}

struct OverviewPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    init(model: AppModel, onLayout: (([String: CGRect]) -> Void)? = nil) {
        self.model = model; observedBluetooth = model.bluetooth; observedCloud = model.cloud
        self.onLayout = onLayout
    }
    var onLayout: (([String: CGRect]) -> Void)? = nil
    @State private var showStyle = false
    @State private var shareRequest: DashboardShareRequest?
    @State private var contentWidth: CGFloat = 0
    private func columns(for metrics: [MetricKind]) -> [GridItem] {
        let minimum = model.cardSize.minimumWidth * max(1, model.fontScale / 1.15)
        let count = MetricLayout.columnCount(width: contentWidth, minimum: minimum, preferred: model.dashboardColumns, spacing: PulseLayout.groupGap)
        return Array(repeating: GridItem(.flexible(), spacing: PulseLayout.groupGap, alignment: .top), count: max(1, min(count, metrics.count)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    commandHeading
                    Spacer(minLength: 8)
                    DashboardConnectionStatus(model: model).background { recordDashboardBounds("dashboard-connections") }
                    dashboardActions.fixedSize()
                }
                VStack(alignment: .leading, spacing: 12) {
                    commandHeading
                    ViewThatFits(in: .horizontal) {
                        HStack { DashboardConnectionStatus(model: model).background { recordDashboardBounds("dashboard-connections") }; Spacer(minLength: 8); dashboardActions.fixedSize() }
                        VStack(alignment: .leading, spacing: 8) { DashboardConnectionStatus(model: model).background { recordDashboardBounds("dashboard-connections") }; dashboardActions }
                    }
                }
            }
            if !model.storageIssues.isEmpty {
                Button { model.openSettings(.sync) } label: {
                    Label(L10n.text("本地保存或读取异常"), systemImage: "exclamationmark.triangle")
                }.buttonStyle(PulseButtonStyle()).tint(.orange)
            }
            if model.preview && model.previewSetup {
                Button(L10n.text("加载演示数据")) { model.previewSetup = false; model.enablePreview() }.buttonStyle(PulseButtonStyle())
            }
            if (!model.preview || model.previewSetup) && !model.bluetooth.sessionActivated && !model.bluetooth.isConnected && model.availableMetricKinds.isEmpty && !model.cloud.isAuthenticated { FirstConnectionGuide(model: model) }
            if model.dashboardGrouped {
                ForEach(MetricLayout.dashboardSections(model.dashboardVisibleMetrics)) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: PulseLayout.itemGap) {
                            Text(section.title).font(PulseTheme.font(size: 14, weight: .semibold)).foregroundStyle(PulseTheme.secondary)
                            Text("\(section.metrics.count)")
                                .font(PulseTheme.font(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(section.id == "focus" ? PulseTheme.mint : PulseTheme.secondary)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background((section.id == "focus" ? PulseTheme.mint : Color.primary).opacity(0.08), in: Capsule())
                            Spacer(minLength: 0)
                        }.accessibilityAddTraits(.isHeader)
                        metricTiers(section.metrics, emphasized: section.id == "focus")
                    }
                }
            } else {
                metricTiers(model.dashboardVisibleMetrics)
            }
            if model.dashboardVisibleMetrics.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "square.grid.2x2").font(.largeTitle)
                    Text(L10n.text(model.availableMetricKinds.isEmpty ? "正在等候手表或账户数据；连接后显示可用指标。" : "选择要展示的指标。"))
                    Button(L10n.text("管理显示指标…")) { model.openSettings(.metricSelection) }
                }.foregroundStyle(PulseTheme.secondary).frame(maxWidth: .infinity).padding(30)
            }
        }.background {
            GeometryReader { proxy in
                Color.clear.onAppear { contentWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { contentWidth = $0 }
            }
        }.sheet(item: $shareRequest) { request in DashboardShareSheet(model: model, request: request) }
    }
    private func metricTiers(_ metrics: [MetricKind], emphasized: Bool = false) -> some View {
        let telemetry = metrics.filter { MetricLayout.hasTelemetry(kind: $0, series: model.series(for: $0)) }
        let tiles = metrics.filter { !MetricLayout.hasTelemetry(kind: $0, series: model.series(for: $0)) }
        return VStack(alignment: .leading, spacing: PulseLayout.groupGap) {
            if !telemetry.isEmpty { metricGrid(telemetry, emphasized: emphasized) }
            if !tiles.isEmpty { metricGrid(tiles, emphasized: emphasized) }
        }
    }
    private func metricGrid(_ metrics: [MetricKind], emphasized: Bool = false) -> some View {
        let gridColumns = columns(for: metrics)
        return LazyVGrid(columns: gridColumns, alignment: .leading, spacing: PulseLayout.groupGap) {
            ForEach(metrics) { kind in
                MetricCard(model: model, kind: kind, emphasized: emphasized)
                    .onDrag { NSItemProvider(object: kind.rawValue as NSString) }
                    .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                        guard let provider = providers.first else { return false }
                        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                            guard let raw = object as? String, let dragged = MetricKind(rawValue: raw) else { return }
                            Task { @MainActor in model.dashboardOrder = MetricLayout.moving(dragged, before: kind, in: model.dashboardVisibleMetrics) }
                        }
                        return true
                    }
                    .contextMenu {
                        Button(L10n.text("分享这项数值")) { shareRequest = DashboardShareRequest(kinds: [kind], valueOnly: true) }
                        Button(L10n.text("分享这张卡片")) { shareRequest = DashboardShareRequest(kinds: [kind]) }
                        Button(L10n.text("移到最前")) { model.dashboardOrder = [kind.rawValue] + model.dashboardVisibleMetrics.filter { $0 != kind }.map(\.rawValue) }
                        Button(L10n.text("从健康看板隐藏")) { model.dashboardMetrics.remove(kind) }
                    }
                    .background {
                        if onLayout != nil {
                            GeometryReader { proxy in
                                let frame = proxy.frame(in: .named("wristbeam-main-content"))
                                Color.clear.preference(key: PulseLayoutBoundsKey.self, value: ["metric-card-\(kind.rawValue)": frame])
                            }
                        }
                    }
            }
        }.frame(maxWidth: metrics.count == 1 ? PulseLayout.metricMaximumWidth : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var refreshStatus: some View {
        HStack(spacing: 8) {
            if model.isRefreshingHealth { ProgressView().controlSize(.small).accessibilityLabel(L10n.text("正在刷新健康数据…")) }
            Text(L10n.text(model.preview ? "演示数据 · 用于功能展示" : model.healthStatus))
                .font(PulseTheme.font(size: 10)).foregroundStyle(PulseTheme.secondary).lineLimit(1)
                .help(L10n.text(model.healthStatus))
        }
    }
    private var dashboardActions: some View {
        PulseFlowLayout(spacing: 8) {
            Button { model.refreshMetricsNow() } label: { Label(L10n.text("刷新"), systemImage: "arrow.clockwise") }
                .help(L10n.text(model.cloud.isAuthenticated ? "刷新同步指标" : "连接设备账号后可刷新云端数据"))
                .disabled(model.preview || !model.cloud.isAuthenticated || model.isRefreshingHealth)
            Button { shareRequest = DashboardShareRequest(kinds: model.dashboardVisibleMetrics) } label: { Label(L10n.text("分享"), systemImage: "square.and.arrow.up") }
                .disabled(model.dashboardVisibleMetrics.isEmpty)
            Button { showStyle.toggle() } label: { Label(L10n.text("显示样式"), systemImage: "slider.horizontal.3") }
                .popover(isPresented: $showStyle, arrowEdge: .bottom) { DashboardStylePanel(model: model, onManage: { showStyle = false; model.openSettings(.metricSelection) }) }
        }.buttonStyle(PulseButtonStyle(compact: true)).controlSize(.small)
            .background { recordDashboardBounds("dashboard-actions") }
    }
    private var commandHeading: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { title; refreshStatus }.fixedSize()
            VStack(alignment: .leading, spacing: 6) { title; refreshStatus }
        }.background { recordDashboardBounds("dashboard-heading") }
    }
    @ViewBuilder private func recordDashboardBounds(_ identifier: String) -> some View {
        if onLayout != nil {
            GeometryReader { proxy in
                Color.clear.preference(key: PulseLayoutBoundsKey.self, value: [identifier: proxy.frame(in: .named("wristbeam-main-content"))])
            }
        }
    }
    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(L10n.text("健康看板")).font(PulseTheme.font(size: 20, weight: .semibold))
            Text(Date(), format: .dateTime.month().day().weekday())
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                .lineLimit(1)
        }
    }
}

struct DevicePage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            PulseSegmentBar(
                options: [
                    (AppPage.watch, L10n.text("连接")),
                    (AppPage.account, L10n.text("设备账号"))
                ],
                selection: Binding(get: { model.page == .account ? AppPage.account : .watch }, set: { model.page = $0 })
            )
            if model.page == .account {
                AccountPage(model: model)
            } else { WatchPage(model: model) }
        }
    }
}

struct WatchPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var bluetooth: WatchBluetooth
    @State private var showPairing = false
    @State private var showDiagnostics = false
    @State private var showForgetConfirmation = false
    init(model: AppModel) { self.model = model; bluetooth = model.bluetooth }
    private var hasSummaryCard: Bool {
        bluetooth.hasSavedWatch || bluetooth.isConnected || bluetooth.isConnecting
    }
    private var showsPairingDisclosure: Bool {
        (bluetooth.hasSavedWatch || bluetooth.canSyncFiles) && !bluetooth.isScanning && !bluetooth.isConnecting
    }
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            if hasSummaryCard {
                connectionSummary
            }
            if !hasSummaryCard && (bluetooth.access != .allowed || bluetooth.managerState == 4) {
                BluetoothPermissionGuide(bluetooth: bluetooth)
            }
            if !showsPairingDisclosure {
                PairingGuide(model: model)
            }
            if !bluetooth.nearby.isEmpty && (!bluetooth.isConnected || bluetooth.isScanning) {
                nearbyDevices
            }
            WatchWeatherCard(weather: model.weather, preview: model.preview)
            groupedOptionsCard
        }.confirmationDialog(L10n.text("忘记这只手表？"), isPresented: $showForgetConfirmation, titleVisibility: .visible) {
            Button(L10n.text("忘记软件中的手表"), role: .destructive) { bluetooth.forgetSavedWatch() }
            Button(L10n.text("取消"), role: .cancel) { }
        } message: {
            Text(L10n.text("下次需要重新连接。已保存的健康数据和账号会保留。"))
        }
    }
    private var connectionSummary: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        summaryIdentity
                        Spacer(minLength: 12)
                        summaryActions
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        summaryIdentity
                        summaryActions
                    }
                }
                if bluetooth.access != .allowed || bluetooth.managerState == 4 {
                    Divider().overlay(PulseTheme.separator)
                    inlineBluetoothNotice
                }
            }
        }
    }
    private var summaryIdentity: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                StatusDot(active: bluetooth.isConnected)
                Text(L10n.text(bluetooth.isConnected ? bluetooth.connectedName : bluetooth.connectionStage(now: model.now).title))
                    .font(PulseTheme.font(size: 16, weight: .semibold))
                WatchBatteryBadge(model: model)
            }
            if !bluetooth.bluetoothStatus.isEmpty && bluetooth.bluetoothStatus != "前往设备页面，按引导授权并连接" {
                Text(L10n.text(bluetooth.bluetoothStatus))
                    .font(PulseTheme.font(size: 12))
                    .foregroundStyle(PulseTheme.secondary)
            }
        }
    }
    private var summaryActions: some View {
        HStack(spacing: 8) {
            if bluetooth.canSyncFiles {
                receiveButton
            } else if bluetooth.isConnected && !bluetooth.protocolReady {
                Button(L10n.text("重新准备数据通道")) { bluetooth.retryProtocol() }
                    .buttonStyle(PulseButtonStyle())
            } else if !bluetooth.isConnected && !bluetooth.isConnecting && bluetooth.hasSavedWatch {
                Button(L10n.text("重新连接手表")) { bluetooth.reconnectSaved() }
                    .buttonStyle(PulseButtonStyle(prominent: true))
                    .tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent)
                    .disabled(model.preview)
            }
            if bluetooth.isConnecting {
                Button(L10n.text("取消连接")) { bluetooth.disconnect() }
                    .buttonStyle(PulseButtonStyle())
            }
            Menu {
                if bluetooth.canSyncFiles {
                    Button(L10n.text("选择同步方式")) { model.openSettings(.sync) }
                }
                if bluetooth.isConnected {
                    Button(L10n.text("断开")) { bluetooth.disconnect() }
                }
                Button(L10n.text("蓝牙设置")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                }
                if bluetooth.hasSavedWatch {
                    Divider()
                    Button(L10n.text("忘记软件中的手表"), role: .destructive) { showForgetConfirmation = true }
                        .disabled(model.preview)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(PulseTheme.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(L10n.text("设备选项"))
        }
    }
    private var inlineBluetoothNotice: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: bluetooth.managerState == 4 ? "exclamationmark.triangle.fill" : "lock.shield")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(bluetooth.managerState == 4 ? .orange : PulseTheme.mint)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text(bluetooth.managerState == 4 ? "Mac 蓝牙当前关闭。请在系统蓝牙设置中开启，再返回此页连接。" : bluetooth.access == .denied ? "蓝牙访问已关闭" : "连接前，先允许蓝牙"))
                    .font(PulseTheme.font(size: 12, weight: .medium))
                if bluetooth.managerState != 4 {
                    Text(L10n.text(bluetooth.access == .denied
                        ? "请打开“系统设置 → 隐私与安全性 → 蓝牙”，允许 WristBeam 访问，再返回此页重试。你仍可登录设备账号查看云端记录。"
                        : "蓝牙用于查找你选择的手表、接收实时指标和原始文件。点击下方连接按钮后，macOS 才会请求权限；请选择“允许”。"))
                        .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                }
            }
            Spacer(minLength: 8)
            if bluetooth.access == .denied {
                Button(L10n.text("打开蓝牙隐私设置")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                }.buttonStyle(PulseButtonStyle(compact: true)).font(PulseTheme.font(size: 11))
            } else if bluetooth.managerState == 4 {
                Button(L10n.text("打开系统蓝牙设置")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                }.buttonStyle(PulseButtonStyle(compact: true)).font(PulseTheme.font(size: 11))
            }
        }
    }
    private var groupedOptionsCard: some View {
        PulseCard(padding: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if showsPairingDisclosure {
                    PulseDisclosure(L10n.text("配对与连接帮助"), isExpanded: $showPairing, embedded: true) {
                        PairingGuide(model: model).padding(.top, 8)
                    }.font(PulseTheme.font(size: 13))
                    Divider().overlay(PulseTheme.separator).padding(.horizontal, 12)
                }
                PulseDisclosure(L10n.text("连接设置"), embedded: true) {
                    BackgroundConnectionGuide(bluetooth: bluetooth)
                }.font(PulseTheme.font(size: 13))
                Divider().overlay(PulseTheme.separator).padding(.horizontal, 12)
                PulseDisclosure(L10n.text("诊断与高级选项"), isExpanded: $showDiagnostics, embedded: true) {
                    diagnostics
                }.font(PulseTheme.font(size: 13))
            }
        }
    }
    private var nearbyDevices: some View {
        VStack(spacing: 9) {
            ForEach(bluetooth.nearby) { watch in
                PulseCard {
                    HStack(spacing: 14) {
                        Image(systemName: "applewatch").font(PulseTheme.font(size: 25)).foregroundStyle(PulseTheme.mint)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.text(watch.name)).font(PulseTheme.font(size: 13, weight: .semibold))
                            Text(watch.shortID).font(PulseTheme.font(size: 10)).foregroundStyle(PulseTheme.secondary)
                        }
                        Spacer()
                        Button(L10n.text("连接")) { bluetooth.connect(watch.id) }.buttonStyle(PulseButtonStyle()).disabled(model.preview || !watch.offersGarmin || bluetooth.isConnecting)
                    }
                }
            }
        }
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(L10n.text("显示其他附近设备"), isOn: $bluetooth.showAllDevices).font(PulseTheme.font(size: 11)).toggleStyle(.checkbox)
            WatchRequestCaptureCard(capture: bluetooth.requestCapture, connected: bluetooth.isConnected, preview: model.preview)
            if bluetooth.isConnected {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    Text(L10n.text("已发现的指标")).font(PulseTheme.font(size: 13, weight: .semibold))
                    ForEach(MetricKind.allCases.filter { !$0.isDeviceStatus && $0.definition.service != nil }) { kind in
                        HStack { MetricIcon(kind: kind).foregroundStyle(PulseTheme.color(kind)); Text(L10n.text(kind.title)); Spacer(); Text(L10n.text(bluetooth.availableMetrics.contains(kind) ? "已收到或已发现" : bluetooth.registeredMetrics.contains(kind) ? "已订阅，等待读数" : "未开放或待检测")).foregroundStyle(PulseTheme.secondary) }.font(PulseTheme.font(size: 12))
                    }
                    Divider().overlay(Color.primary.opacity(0.07))
                    Text(L10n.text(bluetooth.transferStatus)).font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                    Button(L10n.text("导出连接诊断")) { NSWorkspace.shared.activateFileViewerSelecting([bluetooth.diagnosticsURL()]) }.buttonStyle(PulseButtonStyle(compact: true)).font(PulseTheme.font(size: 11))
                }
            }
        }
    }
    private var receiveButton: some View {
        Button(L10n.text("接收手表数据")) { model.syncNow() }
            .buttonStyle(PulseButtonStyle(prominent: true)).tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent).disabled(model.preview)
    }
}

struct AccountPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedUploads: GarminUploadQueue
    @ObservedObject private var cloud: GarminChinaCloud
    @State private var refreshingAccount = false
    init(model: AppModel) {
        observedUploads = model.uploads
        self.model = model; cloud = model.cloud }
    var body: some View {
        VStack(spacing: PulseLayout.sectionGap) {
            PulseCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.text("同步到佳明云")).font(PulseTheme.font(size: 15, weight: .semibold))
                            Text(L10n.text(model.cloudSyncEnabled ? "登录后可读取云端记录。暂存文件由你选择上传。" : "仅本地：无需云账号，直接接收手表数据。"))
                                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                        }
                        Spacer(minLength: 8)
                        Toggle("", isOn: $model.cloudSyncEnabled).labelsHidden().toggleStyle(.switch)
                    }
                    if model.cloudSyncEnabled {
                        Divider().overlay(PulseTheme.separator)
                        HStack(alignment: .center, spacing: 12) {
                            Text(L10n.text("账户区域")).font(PulseTheme.font(size: 13, weight: .medium))
                            Spacer(minLength: 8)
                            PulseSegmentBar(
                                options: GarminRegion.allCases.map { ($0, L10n.text($0.title)) },
                                selection: Binding(get: { cloud.region }, set: { model.showLogin = false; cloud.switchRegion($0) })
                            ).disabled(model.uploads.isSyncing)
                        }
                    } else {
                        Button(L10n.text("查看本地暂存与导出")) { model.openSettings(.sync) }.buttonStyle(PulseButtonStyle(compact: true))
                    }
                }
            }
            if model.cloudSyncEnabled {
                PulseCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "cloud.fill").font(PulseTheme.font(size: 26)).foregroundStyle(PulseTheme.mint)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L10n.text(cloud.isAuthenticated ? cloud.accountName : "Garmin Connect · \(cloud.region.title)")).font(PulseTheme.font(size: 15, weight: .semibold))
                                Text(L10n.text("connect.\(cloud.region.domain)")).font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                            }
                            Spacer()
                            StatusDot(active: cloud.isAuthenticated)
                        }
                        Text(L10n.text(cloud.status)).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).textSelection(.enabled)
                        if cloud.isAuthenticated {
                            HStack(spacing: 8) {
                                Button(L10n.text(refreshingAccount ? "正在刷新账户…" : "刷新账户")) {
                                    guard !refreshingAccount else { return }
                                    refreshingAccount = true
                                    Task { defer { refreshingAccount = false }; await cloud.refreshAccount() }
                                }.buttonStyle(PulseButtonStyle()).disabled(refreshingAccount || model.preview || !model.cloudSyncEnabled)
                                if refreshingAccount { ProgressView().controlSize(.small).accessibilityLabel(L10n.text("正在刷新账户…")) }
                                Button(L10n.text("退出账户")) { cloud.logout() }.buttonStyle(PulseButtonStyle(compact: true)).foregroundStyle(PulseTheme.secondary)
                                Spacer()
                                Link(L10n.text("打开\(cloud.region.title)网站 ↗"), destination: cloud.region.portal).buttonStyle(.plain).font(PulseTheme.font(size: 11, weight: .medium)).foregroundStyle(PulseTheme.mint)
                            }
                        } else {
                            Text(L10n.text("点击登录后，在佳明官方页面输入账号、密码和验证码。软件仅保存可续期的授权令牌，不保存密码；上传方式由你在同步记录中选择。"))
                                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).lineSpacing(3)
                            HStack(spacing: 12) {
                                Button { cloud.prepareLogin(); model.showLogin = true } label: { Label(L10n.text("登录并连接\(cloud.region.title)"), systemImage: "person.crop.circle.badge.checkmark") }
                                    .buttonStyle(PulseButtonStyle(prominent: true)).tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent).disabled(model.preview)
                                Spacer()
                                Link(L10n.text("打开\(cloud.region.title)网站 ↗"), destination: cloud.region.portal).buttonStyle(.plain).font(PulseTheme.font(size: 11, weight: .medium)).foregroundStyle(PulseTheme.mint)
                            }
                        }
                    }
                }
                if cloud.isAuthenticated {
                    PulseCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(L10n.text("同步设备")).font(PulseTheme.font(size: 14, weight: .semibold))
                                Spacer()
                                Text(L10n.text("\(cloud.devices.count) 台设备已关联当前账户。"))
                                    .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                            }
                            if !cloud.devices.isEmpty {
                                PulseMenuPicker("账户关联手表", selection: $cloud.deviceId, choices: cloud.devices.map { .init(L10n.text($0.name), $0.id) })
                                    .onChange(of: cloud.deviceId) { value in model.watchUnitID = value }
                            }
                            PulseDisclosure(L10n.text("手动指定设备"), embedded: true) {
                                TextField(L10n.text("设备编号（连接手表后自动识别）"), text: $model.watchUnitID).textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct MetricSelectionPage: View {
    @ObservedObject var model: AppModel
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    private var destination: MetricDestination { model.selectionDestination }
    private var available: [MetricKind] {
        MetricKind.allCases.filter { model.availableMetricKinds.contains($0) }
    }
    private var matching: [MetricKind] {
        available.filter {
            search.isEmpty
                || $0.title.localizedCaseInsensitiveContains(search)
                || $0.category.title.localizedCaseInsensitiveContains(search)
        }
    }
    private var selectedForActive: [MetricKind] {
        let current = model.selectedMetrics(for: destination)
        return available.filter { current.contains($0) }
    }
    private var destinationOptions: [(MetricDestination, String)] {
        MetricDestination.allCases.map { dest in
            let count = available.filter { model.selectedMetrics(for: dest).contains($0) }.count
            return (dest, "\(L10n.text(dest.title)) · \(count)")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            destinationCard
            catalogCard
        }
    }
    private var destinationCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 12) {
                        PulseSegmentBar(options: destinationOptions, selection: $model.selectionDestination)
                        Spacer(minLength: 8)
                        bulkMenu
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        PulseSegmentBar(options: destinationOptions, selection: $model.selectionDestination)
                        bulkMenu
                    }
                }
                if destination == .menu {
                    menuBarPreviewStrip
                }
                if selectedForActive.isEmpty {
                    Text(L10n.text("尚未选择指标，点击下方卡片添加。"))
                        .font(PulseTheme.font(size: 12))
                        .foregroundStyle(PulseTheme.secondary)
                } else {
                    PulseFlowLayout(spacing: 6) {
                        ForEach(selectedForActive) { kind in
                            Button {
                                model.select([kind], enabled: false, destination: destination)
                            } label: {
                                HStack(spacing: 5) {
                                    MetricIcon(kind: kind, size: 13)
                                        .foregroundStyle(PulseTheme.color(kind))
                                    Text(L10n.text(kind.title))
                                        .font(PulseTheme.font(size: 11, weight: .medium))
                                        .lineLimit(1)
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(PulseTheme.secondary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(PulseTheme.mint.opacity(0.08), in: Capsule())
                                .overlay(Capsule().strokeBorder(PulseTheme.mint.opacity(0.28), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .help(L10n.text("点击移除"))
                        }
                    }
                }
            }
        }
    }
    private var bulkMenu: some View {
        Menu {
            Button(L10n.text("全选")) { model.select(matching, enabled: true, destination: destination) }
            Button(L10n.text("全取消")) { model.select(matching, enabled: false, destination: destination) }
        } label: {
            Label(L10n.text("批量操作"), systemImage: "ellipsis.circle")
                .font(PulseTheme.font(size: 12, weight: .medium))
                .foregroundStyle(PulseTheme.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
    private var menuBarPreviewStrip: some View {
        HStack(spacing: 12) {
            Text(L10n.text("菜单栏预览"))
                .font(PulseTheme.font(size: 11, weight: .medium))
                .foregroundStyle(PulseTheme.secondary)
            HStack(spacing: 10) {
                if selectedForActive.isEmpty {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                } else {
                    ForEach(Array(selectedForActive.prefix(5))) { kind in
                        HStack(spacing: 3) {
                            MetricIcon(kind: kind, size: 13)
                                .foregroundStyle(.primary)
                            Text(model.display(kind))
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(.primary)
                        }
                    }
                    if selectedForActive.count > 5 {
                        Text("+\(selectedForActive.count - 5)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(PulseTheme.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: Capsule())
            Spacer(minLength: 0)
        }
    }
    private var catalogCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(PulseTheme.secondary)
                    TextField(L10n.text("搜索指标或分组"), text: $search)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(PulseTheme.secondary)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(searchFocused ? PulseTheme.mint.opacity(0.75) : PulseTheme.separator.opacity(0.65), lineWidth: 1)
                        .allowsHitTesting(false)
                )

                if matching.isEmpty {
                    Text(L10n.text(search.isEmpty ? "连接手表或读取账户数据后，可用指标会出现在这里。" : "没有匹配的可用指标"))
                        .font(PulseTheme.font(size: 12))
                        .foregroundStyle(PulseTheme.secondary)
                        .padding(.vertical, 20)
                } else {
                    let categories = MetricCategory.allCases.filter { cat in matching.contains { $0.category == cat } }
                    ForEach(categories) { category in
                        let items = matching.filter { $0.category == category }
                        let selectedCount = items.filter { model.selectedMetrics(for: destination).contains($0) }.count
                        let allSelected = selectedCount == items.count
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: category.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(PulseTheme.mint)
                                Text(L10n.text(category.title))
                                    .font(PulseTheme.font(size: 13, weight: .semibold))
                                Text("\(selectedCount)/\(items.count)")
                                    .font(PulseTheme.font(size: 11, design: .monospaced))
                                    .foregroundStyle(PulseTheme.secondary)
                                Spacer()
                                Button(L10n.text(allSelected ? "全取消" : "全选")) {
                                    model.select(items, enabled: !allSelected, destination: destination)
                                }
                                .buttonStyle(.plain)
                                .font(PulseTheme.font(size: 11, weight: .medium))
                                .foregroundStyle(PulseTheme.mint)
                            }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: 10)], spacing: 10) {
                                ForEach(items) { kind in
                                    metricTile(kind)
                                }
                            }
                            if category == .solar {
                                HStack(spacing: 12) {
                                    Text(L10n.text("日照估算阈值"))
                                        .font(PulseTheme.font(size: 12, weight: .medium))
                                    PulseMenuPicker("日照估算阈值", selection: $model.sunlightThreshold,
                                        choices: [1.0, 10, 20, 50, 100].map { .init(L10n.text("太阳能强度 ≥ \(Int($0))%"), $0) })
                                        .frame(maxWidth: 220)
                                    Spacer()
                                }.padding(.top, 4)
                            }
                        }
                        if category != categories.last {
                            Divider().overlay(PulseTheme.separator)
                        }
                    }
                }
            }
        }
    }
    private func metricTile(_ kind: MetricKind) -> some View {
        let isSelected = model.selectedMetrics(for: destination).contains(kind)
        let accent = PulseTheme.color(kind)
        return Button {
            model.select([kind], enabled: !isSelected, destination: destination)
        } label: {
            HStack(spacing: 10) {
                MetricIcon(kind: kind, size: 15)
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(isSelected ? 0.16 : 0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text(kind.title))
                        .font(PulseTheme.font(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(L10n.text("\(model.display(kind)) \(kind.unit)"))
                        .font(PulseTheme.font(size: 11, design: .monospaced))
                        .foregroundStyle(PulseTheme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isSelected ? PulseTheme.mint : PulseTheme.secondary.opacity(0.45))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? PulseTheme.mint.opacity(0.07) : Color.primary.opacity(0.025))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? PulseTheme.mint.opacity(0.5) : PulseTheme.separator.opacity(0.75), lineWidth: isSelected ? 1.2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("\(kind.title) · \(destination.title)"))
        .accessibilityValue(L10n.text(isSelected ? "已选择" : "未选择"))
    }
}

struct LoginSheet: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedCloud: GarminChinaCloud
    init(model: AppModel) {
        self.model = model; observedCloud = model.cloud
    }
    @State private var callbackURL = ""
    @State private var callbackError = ""
    @State private var loginLoading = false
    @State private var copyStatus = ""
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(L10n.text("连接\(model.cloud.region.title)账户"), systemImage: "lock.shield").font(PulseTheme.font(size: 14, weight: .semibold))
                Spacer()
                if loginLoading { ProgressView().controlSize(.small).accessibilityLabel(L10n.text("正在打开官方登录页…")) }
                Button(L10n.text("关闭")) { model.showLogin = false }.buttonStyle(PulseButtonStyle()).keyboardShortcut(.cancelAction)
            }.padding(17).background(PulseTheme.background)
            PulseFlowLayout(spacing: 12) {
                PulseMenuPicker("登录方式", selection: Binding(get: { model.cloud.loginMode }, set: { model.cloud.prepareLogin(mode: $0) }),
                    choices: GarminLoginMode.allCases.map { .init(L10n.text($0.label), $0) }).fixedSize()
                Button(L10n.text("在浏览器中登录 ↗")) {
                    model.cloud.prepareLogin(mode: .portal)
                    NSWorkspace.shared.open(model.cloud.makeLoginURL())
                }.buttonStyle(PulseButtonStyle())
                Button(L10n.text("重新加载")) { model.cloud.prepareLogin() }.buttonStyle(PulseButtonStyle())
                Button(L10n.text("复制登录配置链接")) {
                    NSPasteboard.general.clearContents()
                    copyStatus = NSPasteboard.general.setString(model.cloud.makeLoginURL().absoluteString, forType: .string) ? "链接已复制" : "复制失败，请重试"
                }.buttonStyle(PulseButtonStyle())
            }.font(PulseTheme.font(size: 11)).padding(.horizontal, 17).padding(.bottom, 12).background(PulseTheme.background)
            if !copyStatus.isEmpty { Text(L10n.text(copyStatus)).font(PulseTheme.font(size: 11)).padding(.horizontal, 17).padding(.bottom, 8) }
            GarminLoginWebView(cloud: model.cloud, isLoading: $loginLoading)
            PulseDisclosure(L10n.text("浏览器登录后的连接")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("如内置页面无法登录，可在浏览器完成登录，再将最终的官方回跳地址粘贴到这里。地址只在本机用于完成认证。"))
                        .font(PulseTheme.font(size: 10)).foregroundStyle(PulseTheme.secondary)
                    HStack {
                        SecureField(L10n.text("粘贴官方认证回跳地址"), text: $callbackURL).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(L10n.text("粘贴官方认证回跳地址"))
                        Button(L10n.text("连接")) {
                            if let url = URL(string: callbackURL), model.cloud.handleNavigation(url) { callbackURL = ""; callbackError = "" }
                            else { callbackError = "此地址未包含当前登录方式的有效官方回跳凭据" }
                        }.buttonStyle(PulseButtonStyle(prominent: true)).disabled(callbackURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !callbackError.isEmpty { Text(L10n.text(callbackError)).font(PulseTheme.font(size: 10)).foregroundStyle(.orange) }
                }
            }.font(PulseTheme.font(size: 11)).padding(14).background(PulseTheme.background)
            HStack { Text(L10n.text(model.cloud.status)).font(PulseTheme.font(size: 11)); Spacer() }.padding(14).background(PulseTheme.background)
        }.frame(width: 760, height: 680).foregroundStyle(.primary).preferredColorScheme(model.preferredColorScheme)
    }
}

struct WatchRequestCaptureCard: View {
    @ObservedObject var capture: WatchRequestCapture
    let connected: Bool
    let preview: Bool
    @State private var expanded = false

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                Button { expanded.toggle() } label: {
                    HStack {
                        Label(L10n.text("手表请求诊断"), systemImage: "waveform.path")
                        Spacer()
                        Text(L10n.text(capture.isCapturing ? "正在捕获" : "已停止"))
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }.font(PulseTheme.font(size: 14, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(PulseRowButtonStyle()).accessibilityValue(L10n.text(expanded ? "已展开" : "已收起"))
                Text(L10n.text(connected ? "打开手表天气页面或切换表盘，查看本连接收到的消息。" : "连接手表后打开天气页面；也可先开始捕获，再连接手表。"))
                    .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                PulseFlowLayout {
                    Button(L10n.text(capture.isCapturing ? "停止捕获" : "捕获 10 分钟")) {
                        if capture.isCapturing { capture.stop() } else { capture.start(); expanded = true }
                    }.buttonStyle(PulseButtonStyle(prominent: true)).disabled(preview)
                    Button(L10n.text("导出请求记录")) {
                        if capture.persist() { NSWorkspace.shared.activateFileViewerSelecting([capture.url]) }
                    }.buttonStyle(PulseButtonStyle()).disabled(capture.log.startedAt == nil || preview)
                    Button(L10n.text("清空记录")) { capture.clear() }.buttonStyle(PulseButtonStyle()).disabled(preview || capture.log.startedAt == nil)
                }
                if capture.storageError {
                    Text(L10n.text("请求记录保存失败，请检查本地存储权限。"))
                        .font(PulseTheme.font(size: 12)).foregroundStyle(.orange)
                }
                if expanded {
                    Text(L10n.text("仅保存消息类型和安全字段，隐藏位置与原始内容。"))
                        .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                    Text(L10n.format("消息明细 {0} 条 · 常规通信 {1} 条", String(capture.log.totalEvents), String(capture.log.omittedRoutineMessages)))
                        .font(PulseTheme.font(size: 12, weight: .medium))
                    if !capture.log.routineCategories.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.text("常规通信分类")).fontWeight(.semibold)
                            Text(L10n.text("收到的消息包含请求、数据和回复；协议确认不代表手表发起了新请求。"))
                                .foregroundStyle(PulseTheme.secondary)
                            ForEach(capture.log.routineCategories.sorted { $0.id < $1.id }) { category in
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: category.direction == .watchToMac ? "arrow.down.left" : "arrow.up.right")
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(L10n.text(category.name))
                                        Text(categoryDetail(category)).foregroundStyle(PulseTheme.secondary)
                                    }
                                    Spacer()
                                    Text(L10n.format("{0} 条", String(category.count))).monospacedDigit()
                                    Text(category.lastSeen, style: .time).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                                }
                            }
                        }.font(PulseTheme.font(size: 12))
                    }
                    if capture.log.historicalRoutineMessages > 0 {
                        Text(L10n.format("旧记录中有 {0} 条常规消息未分类；新捕获将显示分类。", String(capture.log.historicalRoutineMessages)))
                            .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                    }
                    if capture.log.unclassifiedRoutineMessages > 0 {
                        Text(L10n.format("另有 {0} 条常规消息超出分类容量。", String(capture.log.unclassifiedRoutineMessages)))
                            .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                    }
                    if capture.log.events.isEmpty {
                        Text(L10n.text("尚无消息明细；常规通信请查看上方分类。"))
                            .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(capture.log.events.suffix(30).reversed()) { event in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Image(systemName: event.direction == .watchToMac ? "arrow.down.left" : "arrow.up.right")
                                        Text(L10n.text(event.name)).fontWeight(.medium)
                                        Spacer()
                                        Text(event.time, style: .time).monospacedDigit()
                                    }
                                    Text(detail(event)).foregroundStyle(PulseTheme.secondary).textSelection(.enabled)
                                }.font(PulseTheme.font(size: 12))
                                Divider()
                            }
                        }
                        Text(L10n.text("显示最近 30 条；导出保留最近 300 条。排队发送不代表手表已收到。"))
                            .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                    }
                }
            }
        }
    }

    private func categoryDetail(_ category: GFDIRequestLog.RoutineCategory) -> String {
        let direction = L10n.text(category.direction == .watchToMac ? "手表 → Mac" : "应用排队发送")
        var parts = [direction, "#\(category.number)"]
        if let target = category.replyTo {
            parts.append(L10n.format("确认 #{0}", String(target)))
        }
        return parts.joined(separator: " · ")
    }

    private func detail(_ event: GFDIRequestLog.Event) -> String {
        let direction = L10n.text(event.direction == .watchToMac ? "手表 → Mac" : "应用排队发送")
        var parts = [direction, "#\(event.number)", "\(event.payloadBytes) B"]
        if let target = event.replyTo, let status = event.status {
            let result = status == 0 ? L10n.text("成功") : status == 2 ? L10n.text("不支持") : "\(status)"
            parts.append(L10n.format("回复 #{0}：{1}", String(target), result))
        }
        if let format = event.weatherFormat, let hours = event.forecastHours {
            parts.append(L10n.format("格式 {0} · 预报 {1} 小时 · 位置已隐藏", String(format), String(hours)))
        } else if event.weatherPayloadValid == false {
            parts.append(L10n.text("天气消息长度不符合已知格式"))
        }
        return parts.joined(separator: " · ")
    }
}
