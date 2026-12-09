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
    var onManage: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.text("显示样式")).font(PulseTheme.font(size: 16, weight: .semibold))
                Spacer()
                Text("\(model.dashboardVisibleMetrics.count) / \(model.availableMetricKinds.count)")
                    .font(PulseTheme.font(size: 10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(PulseTheme.mint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(PulseTheme.mint.opacity(0.10), in: Capsule())
                    .accessibilityLabel(L10n.format("已选 {0} / 可用 {1}", String(model.dashboardVisibleMetrics.count), String(model.availableMetricKinds.count)))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text("每行列数")).foregroundStyle(PulseTheme.secondary)
                PulseSegmentBar(options: [(0, L10n.text("自动")), (2, "2"), (3, "3"), (4, "4")], selection: $model.dashboardColumns)
                    .accessibilityLabel(L10n.text("每行列数"))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.text("卡片尺寸")).foregroundStyle(PulseTheme.secondary)
                PulseSegmentBar(options: PulseCardSize.allCases.map { ($0, $0.title) }, selection: $model.cardSize)
                    .accessibilityLabel(L10n.text("卡片尺寸"))
            }
            Toggle(L10n.text("按类别分组"), isOn: $model.dashboardGrouped).toggleStyle(.switch)
            Divider()
            Button {
                dismiss()
                if let onManage { onManage() } else { model.openSettings(.metricSelection) }
            } label: {
                HStack {
                    Label(L10n.text("管理显示指标…"), systemImage: "checklist")
                    Spacer()
                    Image(systemName: "arrow.up.right").font(PulseTheme.font(size: 10, weight: .semibold))
                }.frame(minHeight: 28).contentShape(Rectangle())
            }.buttonStyle(PulseRowButtonStyle())
        }.padding(18).frame(width: 300).background(PulseTheme.background)
            .font(PulseTheme.font(size: 12)).controlSize(.small)
            .preferredColorScheme(model.preferredColorScheme)
    }
}
