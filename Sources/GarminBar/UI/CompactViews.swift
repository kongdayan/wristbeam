import SwiftUI

private let menuSecondary = Color.primary.opacity(0.68)

/// Route Escape through AppKit's responder chain as well as SwiftUI commands.
final class PulseMenuHostingController: NSHostingController<MenuPopover> {
    var dismissMenu: () -> Void = {}
    override func cancelOperation(_ sender: Any?) { dismissMenu() }
}

private struct MenuBoundsKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
private func menuBounds(_ name: String) -> some View {
    GeometryReader { proxy in
        Color.clear.preference(key: MenuBoundsKey.self, value: [name: proxy.frame(in: .named("menu-content"))])
    }
}

/// A quick glance and a route into the main window; opening this view never starts a sync.
struct MenuPopover: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var observedUploads: GarminUploadQueue
    init(model: AppModel, onLayout: (([String: CGRect]) -> Void)? = nil, onDismiss: @escaping () -> Void = {}) {
        self.model = model; observedBluetooth = model.bluetooth; observedCloud = model.cloud; observedUploads = model.uploads
        self.onLayout = onLayout; self.onDismiss = onDismiss
    }
    var onLayout: (([String: CGRect]) -> Void)? = nil
    var onDismiss: () -> Void = {}
    @Environment(\.colorScheme) private var colorScheme

    private var selected: [MetricKind] {
        let preferred: [MetricKind] = [.bodyBattery, .heartRate, .stress, .steps]
        return (preferred + MetricKind.allCases.filter { !preferred.contains($0) })
            .filter { model.menuMetrics.contains($0) && !$0.isDeviceStatus }
    }
    private var width: CGFloat { 400 * min(1.2, max(1, model.fontScale)) }
    private var canReceiveFiles: Bool {
        !model.preview && !model.isMaintainingLocalStorage && model.bluetooth.canSyncFiles && !model.bluetooth.isTransferringFiles
            && !model.bluetooth.connectIQInstallBusy && !model.bluetooth.connectIQSettingsBusy
            && !model.bluetooth.watchFaceBusy && !model.bluetooth.watchFaceOpenBusy
    }
    private var showMCP: Bool { model.developer.configuration.enabled || model.developer.running }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if selected.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("选择你关心的指标")).font(PulseTheme.font(size: 13.5, weight: .semibold))
                    Text(L10n.text("在菜单栏指标设置中选择要快速查看的数据。"))
                        .font(PulseTheme.font(size: 11.5)).foregroundStyle(menuSecondary)
                    Button(L10n.text("选择指标")) { model.openSettings(.metricSelection) }
                        .buttonStyle(PulseButtonStyle())
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PulseTheme.separator.opacity(0.6), lineWidth: 1).allowsHitTesting(false))
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], alignment: .leading, spacing: 10) {
                    ForEach(Array(selected.prefix(4))) { kind in
                        MenuMetricReading(model: model, kind: kind)
                            .background(menuBounds("metric-" + kind.rawValue))
                    }
                }
                if selected.count > 4 {
                    Button(L10n.format("在看板查看其余 {0} 项", String(selected.count - 4))) { model.openSettings(.overview) }
                        .font(PulseTheme.font(size: 11)).buttonStyle(.link)
                }
            }
            statusStrip
            HStack(spacing: 8) {
                Button { model.openSettings(.overview) } label: {
                    Text(L10n.text("打开健康看板")).frame(maxWidth: .infinity)
                }
                .buttonStyle(PulseButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .background(menuBounds("dashboard"))
                Button { model.floatingEnabled.toggle() } label: {
                    Label(L10n.text(model.floatingEnabled ? "隐藏浮窗" : "显示浮窗"),
                          systemImage: model.floatingEnabled ? "rectangle.slash" : "rectangle.on.rectangle")
                }
                .buttonStyle(PulseButtonStyle())
                .background(menuBounds("floating"))
                .accessibilityValue(L10n.text(model.floatingEnabled ? "已开启" : "已关闭"))
            }
            .controlSize(.regular)
            .font(PulseTheme.font(size: 12, weight: .medium))
        }
        .padding(14)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .background(PulseTheme.background)
        .tint(PulseTheme.mint)
        .preferredColorScheme(model.preferredColorScheme)
        .environment(\.locale, L10n.locale)
        .background(menuBounds("content"))
        .coordinateSpace(name: "menu-content")
        .onPreferenceChange(MenuBoundsKey.self) { onLayout?($0) }
        .onExitCommand(perform: onDismiss)
        .id(model.language)
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                brandIdentity
                Spacer(minLength: 6)
                watchStatusControl
                moreMenuButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    brandIdentity
                    Spacer(minLength: 6)
                    moreMenuButton
                }
                watchStatusControl
            }
        }
    }

    private var brandIdentity: some View {
        HStack(spacing: 7) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PulseTheme.mint)
                .frame(width: 24, height: 24)
                .background(PulseTheme.mint.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(L10n.text("腕映"))
                .font(PulseTheme.font(size: 15, weight: .semibold))
                .lineLimit(1)
            if PulseRuntime.isDevelopmentBuild || model.preview {
                Text(model.preview ? L10n.text("演示预览") : "Dev")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PulseTheme.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .accessibilityLabel(L10n.text("开发构建"))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder private var watchStatusControl: some View {
        if model.bluetooth.isConnected {
            Button { model.openSettings(.watch) } label: {
                HStack(spacing: 5) {
                    StatusDot(active: true)
                    Text(L10n.text(model.workflow.connectionTitle)).lineLimit(1)
                    WatchBatteryBadge(model: model)
                }
                .font(PulseTheme.font(size: 11, weight: .medium))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(PulseTheme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(PulseTheme.separator.opacity(0.6), lineWidth: 1).allowsHitTesting(false))
            }
            .buttonStyle(.plain)
            .help(L10n.text(model.bluetooth.status))
        } else {
            Button { model.openSettings(.watch) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "applewatch").font(.system(size: 10.5, weight: .medium))
                    Text(L10n.text("连接手表")).lineLimit(1)
                }
                .font(PulseTheme.font(size: 11, weight: .medium))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), in: Capsule())
                .overlay(Capsule().strokeBorder(PulseTheme.separator.opacity(0.7), lineWidth: 1).allowsHitTesting(false))
            }
            .buttonStyle(.plain)
            .disabled(model.bluetooth.isConnecting)
            .background(menuBounds("connect"))
        }
    }

    private var moreMenuButton: some View {
        Menu {
            Button(L10n.text("选择指标")) { model.openSettings(.metricSelection) }
            Button(L10n.text("接收手表文件")) { model.syncNow() }.disabled(!canReceiveFiles)
            Button(L10n.text("同步记录")) { model.openSettings(.sync) }
            Divider()
            Button(L10n.text("设置…")) { model.openSettings(model.settingsPage) }
                .keyboardShortcut(",", modifiers: .command)
            Button(L10n.text("退出腕映")) { model.onQuit?() }.keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PulseTheme.secondary)
                .frame(width: 26, height: 26)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.045), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 26, height: 26)
        .help(L10n.text("更多操作"))
        .accessibilityLabel(L10n.text("更多操作"))
        .background(menuBounds("actions"))
    }

    private var statusStrip: some View {
        VStack(spacing: 0) {
            Button { model.openSettings(.sync) } label: {
                HStack(spacing: 9) {
                    if model.bluetooth.isTransferringFiles || model.uploads.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: model.workflow.storageFailed ? "exclamationmark.triangle.fill" : "externaldrive")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(model.workflow.storageFailed ? PulseTheme.warning : PulseTheme.mint)
                            .frame(width: 16)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text(model.workflow.summary))
                            .font(PulseTheme.font(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        Text(model.cloudSyncEnabled
                             ? L10n.text(model.workflow.accountTitle) + " · " + L10n.text(model.workflow.transferTitle)
                             : L10n.text("仅本地"))
                            .font(PulseTheme.font(size: 10.5))
                            .foregroundStyle(menuSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PulseTheme.secondary.opacity(0.65))
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(PulseRowButtonStyle())
            .help(L10n.text("查看同步记录"))

            if showMCP {
                Divider().padding(.horizontal, 11).opacity(0.6)
                MenuIntegrationStatus(access: model.developer) { model.openSettings(.developer) }
            }
        }
        .background(PulseTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(PulseTheme.separator.opacity(colorScheme == .dark ? 0.8 : 0.6), lineWidth: 1)
                .allowsHitTesting(false)
        )
    }
}

private struct MenuMetricReading: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var hovered = false
    let kind: MetricKind

    private var accent: Color { PulseTheme.color(kind) }
    private var sample: MetricSample? {
        guard let sample = model.metrics[kind], sample.value.isFinite,
              sample.timestamp.timeIntervalSince(model.now) <= 60 else { return nil }
        return sample
    }
    private var value: String {
        guard let sample else { return "—" }
        if kind == .hrvStatus { return GarminHRVStatus(rawValue: Int(sample.value))?.title ?? "—" }
        return sample.formatted
    }
    private var stale: Bool { sample.map { model.freshness($0).stale } ?? true }
    private var source: String {
        guard let sample else { return L10n.text("暂无记录") }
        switch sample.origin {
        case .watch: return L10n.text("手表")
        case .cloud: return L10n.text("云端")
        case .estimated: return L10n.text("估算")
        }
    }
    private var recordedAt: String {
        guard let sample else { return "—" }
        let time = sample.timestamp.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
        if sample.timestampIsMeasurement == false {
            return Calendar.current.isDate(sample.timestamp, inSameDayAs: model.now)
                ? time : sample.timestamp.formatted(.dateTime.month().day().locale(L10n.locale))
        }
        if Calendar.current.isDate(sample.timestamp, inSameDayAs: model.now) {
            let age = max(0, model.now.timeIntervalSince(sample.timestamp))
            if !stale, age < 60 { return L10n.text("刚刚") }
            if !stale, age < 3600 { return L10n.format("{0} 分钟前", String(max(1, Int(age / 60)))) }
            return time
        }
        return sample.timestamp.formatted(.dateTime.month().day().locale(L10n.locale))
    }
    private var progress: Double? {
        guard let v = sample?.value else { return nil }
        if ["bodyBattery", "stress", "spo2"].contains(kind.rawValue) { return min(1, max(0, v / 100)) }
        if kind == .steps, let goal = model.metrics[MetricKind(rawValue: "daily.dailyStepGoal")!]?.value, goal > 0 {
            return min(1, max(0, v / goal))
        }
        return nil
    }
    private var hasSparkline: Bool {
        guard sample != nil else { return false }
        if kind.isOvernightHRV && kind != .hrvStatus { return !(model.series(for: kind)?.values.isEmpty ?? true) }
        if kind.timelineKind != nil { return !(model.series(for: kind)?.values.isEmpty ?? true) }
        return false
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 11, style: .continuous) }

    var body: some View {
        Button { model.openMetric(kind, day: sample?.timestamp) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    MetricIcon(kind: kind, size: 13).foregroundStyle(accent)
                    Text(kind.title)
                        .font(PulseTheme.font(size: 11.5, weight: .medium))
                        .foregroundStyle(menuSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(recordedAt)
                        .font(PulseTheme.font(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.secondary.opacity(0.85))
                        .lineLimit(1)
                }

                HStack(alignment: .center, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(value)
                            .font(PulseTheme.font(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if sample != nil {
                            Text(kind.unit)
                                .font(PulseTheme.font(size: 10))
                                .foregroundStyle(menuSecondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 2)
                    if hasSparkline {
                        inlineSparkline
                            .frame(width: 52, height: 24)
                    }
                }
                .frame(height: 32 * min(1.5, max(1, model.fontScale)), alignment: .leading)

                ZStack(alignment: .leading) {
                    if let progress {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.07))
                                Capsule()
                                    .fill(LinearGradient(colors: [accent.opacity(0.75), accent], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(3, geo.size.width * progress))
                            }
                        }
                    } else {
                        Rectangle().fill(PulseTheme.separator.opacity(0.35)).frame(height: 0.75)
                    }
                }
                .frame(height: 3.5)

                HStack(spacing: 4) {
                    Text(kind == .steps && sample != nil ? source + " · " + L10n.text("今日累计") : source)
                        .font(PulseTheme.font(size: 10))
                        .foregroundStyle(menuSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if sample != nil, stale {
                        Text(L10n.text("旧读数"))
                            .font(PulseTheme.font(size: 9.5, weight: .semibold))
                            .foregroundStyle(PulseTheme.warning)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(PulseTheme.warning.opacity(0.13), in: Capsule())
                            .lineLimit(1)
                    }
                }
                .frame(height: 16 * min(1.4, max(1, model.fontScale)), alignment: .center)
            }
            .padding(.horizontal, 11).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(PulseTheme.surface)
                    RadialGradient(
                        colors: [accent.opacity(colorScheme == .dark ? 0.1 : 0.045), Color.clear],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: 95
                    )
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }
            .overlay(
                shape.strokeBorder(
                    hovered ? accent.opacity(0.65) : PulseTheme.separator.opacity(colorScheme == .dark ? 0.8 : 0.6),
                    lineWidth: 1
                ).allowsHitTesting(false)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.detail(kind))
        .onHover { hovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.title), \(value) \(kind.unit), \(source), \(sample != nil && stale ? L10n.text("旧读数") : ""), \(recordedAt)")
        .accessibilityHint(L10n.text("打开指标详情"))
    }

    @ViewBuilder private var inlineSparkline: some View {
        if kind.isOvernightHRV {
            HRVTrendMiniChart(series: model.series(for: kind))
        } else if let canonical = kind.timelineKind {
            MetricMiniChart(series: model.series(for: kind), kind: canonical, axes: false).equatable()
        }
    }
}

private struct MenuIntegrationStatus: View {
    @ObservedObject var access: DeveloperAccess
    let open: () -> Void
    var body: some View {
        if access.configuration.enabled || access.running {
            Button(action: open) {
                HStack(spacing: 9) {
                    StatusDot(active: access.running)
                        .frame(width: 16)
                    Text(L10n.text(access.running ? "MCP 已启用" : "MCP 未运行"))
                        .font(PulseTheme.font(size: 11.5, weight: .medium))
                        .foregroundStyle(access.running ? Color.primary : menuSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PulseTheme.secondary.opacity(0.65))
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(PulseRowButtonStyle())
            .help(L10n.text("开发者集成"))
        }
    }
}
