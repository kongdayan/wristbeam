import SwiftUI

struct PreferencesPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var observedUpdater: PulseUpdater
    @ObservedObject private var bluetooth: WatchBluetooth
    init(model: AppModel) {
        observedCloud = model.cloud; observedUpdater = model.updater
        self.model = model; self.bluetooth = model.bluetooth }
    var body: some View {
        VStack(alignment:.leading,spacing:23) {
            switch model.settingsPage {
            case .appearance: appearance
            case .metricSelection: MetricSelectionPage(model:model)
            case .refresh: refresh
            case .developer: DeveloperSettingsPage(access:model.developer,kinds:MetricKind.allCases.filter { model.availableMetricKinds.contains($0) })
            case .updates: SoftwareUpdatePage(model:model)
            case .about: about
            default: general
            }
        }.frame(maxWidth: PulseLayout.contentMaximumWidth, alignment: .leading).controlSize(.regular)
    }
    private var general: some View {
        VStack(spacing: PulseLayout.sectionGap) {
            PreferenceBlock(title:"语言与地区") {
                PreferenceLine(title:"语言 / Language", showDivider: false) {
                    PulseMenuPicker("语言 / Language", selection: $model.language, choices: PulseLanguage.allCases.map { .init(L10n.text($0.title), $0) })
                }
            }
            PreferenceBlock(title:"应用与连接") {
                PreferenceLine(title:"启动时连接已配对手表",note:"默认关闭。完成授权和首次配对后，可主动开启；以后启动只恢复已保存的手表，不会弹出首次授权。") {
                    Toggle("",isOn:$bluetooth.connectsOnLaunch).labelsHidden().toggleStyle(.switch).disabled(model.preview || model.bluetooth.access != .allowed || !model.bluetooth.hasSavedWatch)
                }
                PreferenceLine(title:"连接后断线自动重连",note:"只恢复本次主动建立的连接。", showDivider: false) {
                    Toggle("",isOn:$bluetooth.autoReconnect).labelsHidden().toggleStyle(.switch)
                }
            }
            PreferenceBlock(title:"同步与本地数据") {
                PreferenceLine(title:"同步设置",note:"在同步记录中管理自动上传、同步间隔与原始文件；在设备中管理配对和云账号。") {
                    Button(L10n.text("同步记录")) { model.openSettings(.sync) }
                }
                PreferenceLine(title:"设备账号", showDivider: false) { Button(L10n.text("设备账号")) { model.openSettings(.account) } }
            }
        }
    }
    private var appearance: some View {
        VStack(spacing: PulseLayout.sectionGap) {
            PreferenceBlock(title:"外观与阅读") {
                PreferenceLine(title:"颜色模式") {
                    PulseMenuPicker("颜色模式", selection: $model.appearance, choices: PulseAppearance.allCases.map { .init(L10n.text($0.title), $0) })
                }
                PreferenceLine(title:"字体大小", showDivider: false) {
                    HStack(spacing: 12) {
                        Slider(value:$model.fontScale,in:1...1.6,step:0.05)
                            .accessibilityLabel(L10n.text("字体大小"))
                            .accessibilityValue("\(Int((model.fontScale * 100).rounded()))%")
                        Text("\(Int((model.fontScale * 100).rounded()))%").monospacedDigit().fixedSize().accessibilityHidden(true)
                    }
                }
            }
            PreferenceBlock(title:"浮窗") {
                PreferenceLine(title:"显示浮动窗口", showDivider: model.floatingEnabled) { Toggle("",isOn:$model.floatingEnabled).labelsHidden().toggleStyle(.switch) }
                if model.floatingEnabled {
                    PreferenceLine(title:"显示方式",note:"紧凑查看当前值，详细展开历史曲线。") {
                        PulseSegmentBar(options: [(false, L10n.text("紧凑")), (true, L10n.text("详细"))], selection: $model.floatingDetailed)
                    }
                    PreferenceLine(title:"浮窗尺寸") {
                        PulseMenuPicker("浮窗尺寸", selection: $model.floatingSize, choices: PulsePanelSize.allCases.map { .init(L10n.text($0.title), $0) })
                    }
                    PreferenceLine(title:"指标选择",note:"点击图标切换指标，横向滚动查看更多。", showDivider: false) { Button(L10n.text("选择指标")) { model.openSettings(.metricSelection) } }
                }
            }
            PreferenceBlock(title:"健康看板") {
                PreferenceLine(title:"按类别分组") { Toggle("",isOn:$model.dashboardGrouped).labelsHidden().toggleStyle(.switch) }
                PreferenceLine(title:"看板每行") {
                    PulseMenuPicker("看板每行", selection: $model.dashboardColumns, choices: [.init(L10n.text("自动适应"), 0)] + (1...4).map { .init(L10n.text("\($0) 张"), $0) })
                }
                PreferenceLine(title:"卡片尺寸", showDivider: false) { PulseMenuPicker("卡片尺寸", selection: $model.cardSize, choices: PulseCardSize.allCases.map { .init(L10n.text($0.title), $0) }) }
            }
        }
    }
    private var refresh: some View {
        PreferenceBlock(title:"指标刷新") {
            PreferenceLine(title:"自动刷新云端指标与全天曲线",note:"按设定间隔刷新，文件同步完成后立即更新。") { Toggle("",isOn:$model.autoRefreshMetrics).labelsHidden().toggleStyle(.switch) }
            if model.autoRefreshMetrics {
                PreferenceLine(title:"指标刷新间隔") { PulseMenuPicker("指标刷新间隔", selection: $model.metricRefreshInterval, choices: [.init(L10n.text("1 分钟"), 1), .init(L10n.text("5 分钟"), 5), .init(L10n.text("15 分钟"), 15)]) }
            }
            PreferenceLine(title:"刷新同步指标", showDivider: false) { Button(L10n.text("立即刷新指标与曲线")) { model.refreshMetricsNow() }.disabled(model.preview || !model.cloud.isAuthenticated || model.isRefreshingHealth) }
        }
    }
    private var aboutVersionLabel: String {
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !build.isEmpty {
            return "v\(model.updater.displayVersion) (\(build))"
        }
        return "v\(model.updater.displayVersion)"
    }
    private var about: some View {
        VStack(spacing: PulseLayout.sectionGap) {
            VStack(spacing:10) {
                Image(systemName:"waveform.path.ecg").font(.system(size:48)).foregroundStyle(PulseTheme.mint)
                Text(L10n.text("腕映")).font(PulseTheme.font(size:24,weight:.semibold))
                Text(L10n.text("腕上健康，桌面可见。")).foregroundStyle(PulseTheme.secondary)
                Text(aboutVersionLabel).font(PulseTheme.font(size:12,design:.monospaced)).foregroundStyle(PulseTheme.secondary)
            }.frame(maxWidth:.infinity).padding(.vertical,18)
            PreferenceBlock(title:"开源项目") {
                PreferenceLine(title:"源代码") { Link("GitHub ↗",destination:URL(string:"https://github.com/kongdayan/wristbeam")!) }
                PreferenceLine(title:"反馈") { Link("GitHub Issues ↗",destination:URL(string:"https://github.com/kongdayan/wristbeam/issues")!) }
                PreferenceLine(title:"开源许可") { Link("MIT License ↗",destination:URL(string:"https://github.com/kongdayan/wristbeam/blob/main/LICENSE")!) }
                PreferenceLine(title:"软件更新", showDivider: false) { Button(L10n.text("检查更新")) { model.openSettings(.updates) } }
            }
        }
    }
}
