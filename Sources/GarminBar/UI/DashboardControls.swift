import SwiftUI

struct WatchBatteryBadge: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    init(model: AppModel) {
        self.model = model; observedBluetooth = model.bluetooth
    }
    private var sample: MetricSample? {
        guard let sample = model.metrics[.watchBattery], sample.value.isFinite, (0...100).contains(sample.value) else { return nil }
        return sample
    }
    private func symbol(_ percent: Int) -> String {
        if model.bluetooth.batteryCharging == true { return "battery.100percent.bolt" }
        if percent <= 10 { return "battery.0percent" }
        if percent <= 30 { return "battery.25percent" }
        if percent <= 55 { return "battery.50percent" }
        if percent <= 80 { return "battery.75percent" }
        return "battery.100percent"
    }
    var body: some View {
        if let sample {
            let percent = Int(sample.value.rounded())
            HStack(spacing: 4) {
                Image(systemName: symbol(percent))
                    .foregroundStyle(model.isStale(.watchBattery) ? Color.secondary : percent <= 20 ? Color.orange : PulseTheme.mint)
                Text("\(percent)%").monospacedDigit().lineLimit(1)
            }.font(PulseTheme.font(size: 11, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(model.isStale(.watchBattery) ? Color.secondary : Color.primary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.format("手表电量：{0}%", String(percent)))
                .help(L10n.format("上次更新：{0}", sample.timestamp.formatted(.dateTime.hour().minute().locale(L10n.locale))))
        }
    }
}

struct DashboardConnectionStatus: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var observedUploads: GarminUploadQueue
    init(model: AppModel) {
        self.model = model; observedBluetooth = model.bluetooth; observedCloud = model.cloud; observedUploads = model.uploads
    }
    @Environment(\.colorScheme) private var colorScheme
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
    var body: some View {
        HStack(spacing: 4) {
            Button { model.page = .watch } label: {
                HStack(spacing: 6) {
                    Image(systemName: "applewatch")
                    Text(L10n.text(model.workflow.connectionTitle))
                    WatchBatteryBadge(model: model)
                    StatusDot(active: model.bluetooth.isConnected)
                }.padding(.vertical, 4).padding(.horizontal, 6).contentShape(Rectangle())
            }.help(L10n.text(model.bluetooth.status))
            Divider().frame(height: 14).padding(.horizontal, 2)
            Button { model.page = .account } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.workflow.accountSymbol)
                    Text(L10n.text(model.workflow.accountTitle))
                    StatusDot(active: model.workflow.cloudActive)
                }.padding(.vertical, 4).padding(.horizontal, 6).contentShape(Rectangle())
            }.help(L10n.text(model.cloud.region.title))
        }.fixedSize(horizontal: true, vertical: false)
            .buttonStyle(PulseRowButtonStyle()).font(PulseTheme.font(size: 11, weight: .medium))
            .padding(4).background(PulseTheme.surface, in: shape)
            .overlay(shape.strokeBorder(PulseTheme.separator.opacity(colorScheme == .dark ? 0.85 : 0.65), lineWidth: 1).allowsHitTesting(false))
    }
}

struct DashboardStylePanel: View {
    @ObservedObject var model: AppModel
    @State private var search = ""
    @State private var expanded = Set(MetricCategory.allCases)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var available: [MetricKind] {
        MetricKind.allCases.filter { model.availableMetricKinds.contains($0) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }
    }
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.text("显示样式")).font(PulseTheme.font(size: 18, weight: .semibold))
                Spacer()
                Text("\(model.dashboardVisibleMetrics.count) / \(model.availableMetricKinds.count)")
                    .font(PulseTheme.font(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(PulseTheme.mint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(PulseTheme.mint.opacity(0.12), in: Capsule())
            }
            HStack {
                Text(L10n.text("每行"))
                PulseMenuPicker("每行", selection: $model.dashboardColumns,
                    choices: [.init(L10n.text("自动适应"), 0)] + (1...4).map { .init(L10n.text("\($0) 张卡片"), $0) })
            }
            Picker(L10n.text("卡片"), selection: $model.cardSize) {
                ForEach(PulseCardSize.allCases) { Text(L10n.text($0.title)).tag($0) }
            }.pickerStyle(.segmented)
            Toggle(L10n.text("按类别分组"), isOn: $model.dashboardGrouped).toggleStyle(.switch)
            Text(L10n.text("前三项为重点指标；其余按类别显示。关闭分组可自由排序。"))
                .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
            Divider()
            HStack {
                Text(L10n.text("看板指标")).font(PulseTheme.font(size: 13, weight: .semibold))
                Spacer()
                Text("\(model.dashboardVisibleMetrics.count) / \(model.availableMetricKinds.count)").foregroundStyle(PulseTheme.secondary)
            }
            PulseFlowLayout {
                Button(L10n.text("全选")) { model.dashboardMetrics.formUnion(model.availableMetricKinds) }
                Button(L10n.text("基础选择")) { model.dashboardMetrics = DashboardSharing.basicMetrics.intersection(model.availableMetricKinds) }
                Button(L10n.text("全取消")) { model.dashboardMetrics = [] }
            }.buttonStyle(PulseButtonStyle()).controlSize(.small)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(PulseTheme.secondary)
                TextField(L10n.text("搜索指标"), text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(PulseTheme.secondary) }
                        .buttonStyle(.plain).accessibilityLabel(L10n.text("清除搜索"))
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PulseTheme.separator.opacity(0.7), lineWidth: 1).allowsHitTesting(false))
            Group {
                VStack(spacing: 6) {
                    ForEach(MetricCategory.allCases) { category in
                        let items = available.filter { $0.category == category }
                        if !items.isEmpty {
                            let isOpen = expanded.contains(category) || !search.isEmpty
                            VStack(spacing: 5) {
                                HStack {
                                    Button {
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.85)) {
                                            if expanded.contains(category) { expanded.remove(category) } else { expanded.insert(category) }
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .semibold))
                                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                                                .frame(width: 14)
                                            Text(category.title); Spacer()
                                        }.contentShape(Rectangle())
                                    }.buttonStyle(PulseRowButtonStyle())
                                    Button(L10n.text(items.allSatisfy { model.dashboardMetrics.contains($0) } ? "全取消" : "全选")) {
                                        model.select(items, enabled: !items.allSatisfy { model.dashboardMetrics.contains($0) }, destination: .dashboard)
                                    }.buttonStyle(.borderless)
                                }.font(PulseTheme.font(size: 12, weight: .semibold)).padding(.vertical, 7)
                                if isOpen {
                                    ForEach(items) { kind in
                                        Toggle(isOn: Binding(get: { model.dashboardMetrics.contains(kind) }, set: {
                                            model.select([kind], enabled: $0, destination: .dashboard)
                                        })) {
                                            HStack(spacing: 9) {
                                                MetricIcon(kind: kind).foregroundStyle(PulseTheme.color(kind)).frame(width: 19).accessibilityHidden(true)
                                                Text(kind.title).fixedSize(horizontal: false, vertical: true); Spacer()
                                            }
                                        }.toggleStyle(.checkbox).padding(.vertical, 6)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Text(L10n.text("拖动卡片调整顺序；点击卡片进入全天图表和原始时间记录。"))
                .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
            Divider()
            HStack {
                Text(L10n.text("刷新同步指标")).font(PulseTheme.font(size: 12))
                Spacer()
                Button { model.refreshMetricsNow() } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.preview || model.isRefreshingHealth).accessibilityLabel(L10n.text("刷新同步指标"))
            }
        }.padding(22)
        }.frame(width: 370, height: 640).background(PulseTheme.background)
            .font(PulseTheme.font(size: 13)).controlSize(.regular).buttonStyle(PulseButtonStyle())
            .preferredColorScheme(model.preferredColorScheme)
    }
}
