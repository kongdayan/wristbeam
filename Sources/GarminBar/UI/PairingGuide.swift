import SwiftUI

struct PairingGuide: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var bluetooth: WatchBluetooth
    @State private var showHelp = false
    @State private var showDetails = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(model: AppModel) {
        observedCloud = model.cloud
        self.model = model; bluetooth = model.bluetooth }
    private var stage: WatchSetupStep {
        WatchSetupStep.resolve(scanning: bluetooth.isScanning, discovered: !bluetooth.nearby.isEmpty,
                               connecting: bluetooth.isConnecting, connected: bluetooth.isConnected, filesReady: bluetooth.canSyncFiles)
    }
    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.text("一步步连接手表")).font(PulseTheme.font(size: 17, weight: .semibold))
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(WatchSetupStep.allCases.enumerated()), id: \.element.rawValue) { index, step in
                        let completed = step.rawValue < stage.rawValue
                        let current = step == stage
                        VStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(completed ? PulseTheme.mint : current ? PulseTheme.mint.opacity(0.14) : Color.primary.opacity(0.05))
                                    .frame(width: 32, height: 32)
                                if current {
                                    Circle().strokeBorder(PulseTheme.mint, lineWidth: 1.75).frame(width: 32, height: 32)
                                }
                                if completed {
                                    Image(systemName: "checkmark")
                                        .font(PulseTheme.font(size: 13, weight: .bold))
                                        .foregroundStyle(PulseTheme.onAccent)
                                } else {
                                    Text("\(step.rawValue + 1)")
                                        .font(PulseTheme.font(size: 13, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(current ? PulseTheme.mint : PulseTheme.secondary)
                                }
                            }
                            Text(L10n.text(step.title))
                                .font(PulseTheme.font(size: 12, weight: current ? .semibold : .regular))
                                .foregroundStyle(current || completed ? Color.primary : PulseTheme.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(current ? L10n.text("当前步骤") : "")
                        if index + 1 < WatchSetupStep.allCases.count {
                            Rectangle()
                                .fill(step.rawValue < stage.rawValue ? PulseTheme.mint : PulseTheme.separator.opacity(0.65))
                                .frame(height: 1.5)
                                .frame(minWidth: 16, maxWidth: .infinity)
                                .padding(.horizontal, 4)
                                .padding(.top, 15)
                        }
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: stage)
                if stage == .prepare || stage == .choose {
                    Text(L10n.text("本能 2 太阳能：长按 MENU → 手机 → 配对手机。让手表靠近 Mac；手机若占用连接，暂时关闭手机蓝牙。保持心率广播关闭。")).font(PulseTheme.font(size: 13)).lineSpacing(4)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { scanButton; scanSecondaryActions }
                        VStack(alignment: .leading, spacing: 10) { scanButton; scanSecondaryActions }
                    }.disabled(model.preview || bluetooth.access == .denied || bluetooth.access == .restricted)
                    if bluetooth.isScanning { ProgressView(L10n.text("在下方选择出现的 Garmin 手表…")).controlSize(.small) }
                } else if stage == .confirm {
                    ProgressView(L10n.text("正在准备数据通道"))
                    Text(L10n.text("如 Mac 或手表出现配对码，请核对并确认，然后等待连接完成。")).font(PulseTheme.font(size: 13)).lineSpacing(4)
                }
                if stage == .sync {
                    Text(L10n.text("手表已就绪。可直接接收数据，也可按需连接云账号。"))
                        .font(PulseTheme.font(size: 13)).foregroundStyle(PulseTheme.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack { syncButton; accountButton }
                        VStack(alignment: .leading, spacing: 10) { syncButton; accountButton }
                    }
                }
                PulseDisclosure(L10n.text("连接详情"), isExpanded: $showDetails, embedded: true) {
                    VStack(alignment: .leading, spacing: 12) {
                        check("蓝牙连接", done: bluetooth.isConnected, detail: bluetooth.status)
                        check("佳明协议协商", done: bluetooth.protocolReady, detail: bluetooth.transferStatus)
                        check("实时指标", done: bluetooth.liveSampleCount > 0, detail: bluetooth.lastLiveSampleAt.map { "已收到 \(bluetooth.liveSampleCount) 条读数 · 最近 \($0.formatted(Date.FormatStyle(date: .omitted, time: .standard).locale(L10n.locale)))" } ?? "等待佳明服务通知")
                        check("原始文件通道", done: bluetooth.canSyncFiles, detail: bluetooth.canSyncFiles ? "就绪，可检查运动与全天健康文件" : "尚未就绪，配对完成并不代表文件通道可用")
                    }
                    if bluetooth.isConnected {
                        Button(L10n.text("重新建立协议通道")) { bluetooth.retryProtocol() }
                            .buttonStyle(PulseButtonStyle()).disabled(model.preview)
                    }
                }.font(PulseTheme.font(size: 12))
                PulseDisclosure(L10n.text("连接不上 / 没有数据"), isExpanded: $showHelp, embedded: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("1. 搜不到：确认 Mac 蓝牙权限已允许；手表停留在手机配对界面，再点“重新扫描”。"))
                        Text(L10n.text("2. 搜到但连不上：暂时关闭手机蓝牙。重配对后，手表的蓝牙标识可能改变，请选择新扫描到的手表。"))
                        Text(L10n.text("3. 已连上但没有读数：核对系统与手表的确认提示；查看上方协议状态，再点“重新建立协议通道”。"))
                        Text(L10n.text("4. 有读数但文件不同步：登录手表绑定的同一区域、同一佳明账户。运动结束后要选择“保存”；待上传目录为空时，可在同步记录中读取最近一次运动。"))
                        Link(L10n.text("佳明本能 2 官方配对说明 ↗"), destination: URL(string: "https://www8.garmin.com/manuals/webhelp/GUID-31D23DBB-57C2-4DF7-A0C9-8D1A00AB4BE7/EN-US/GUID-4C14822E-F472-4C3A-B33C-BB50407ADDE5.html")!)
                    }.font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).lineSpacing(4)
                }
            }
        }
    }
    private var scanButton: some View {
        Button { bluetooth.beginPairing() } label: {
            Label(L10n.text(bluetooth.access == .notDetermined ? "允许蓝牙并查找手表" : bluetooth.isScanning ? "重新扫描" : "手表已准备，查找设备"), systemImage: "antenna.radiowaves.left.and.right")
        }.buttonStyle(PulseButtonStyle(prominent: true)).tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent)
    }
    @ViewBuilder private var scanSecondaryActions: some View {
        if bluetooth.hasSavedWatch && !bluetooth.isScanning && !bluetooth.isConnecting {
            Button(L10n.text("连接已配对手表")) { bluetooth.reconnectSaved() }.buttonStyle(PulseButtonStyle())
        }
        if bluetooth.isScanning { Button(L10n.text("停止扫描")) { bluetooth.stopScan() }.buttonStyle(PulseButtonStyle()) }
    }
    private var syncButton: some View {
        Button(L10n.text("接收手表数据")) { model.syncNow() }
            .buttonStyle(PulseButtonStyle(prominent: true)).tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent)
            .disabled(model.preview || !bluetooth.canSyncFiles)
    }
    private var accountButton: some View {
        Button(L10n.text(model.cloud.isAuthenticated ? "设置同步方式" : "连接设备账号")) {
            model.openSettings(model.cloud.isAuthenticated ? .sync : .account)
        }.buttonStyle(PulseButtonStyle())
    }
    private func check(_ title: String, done: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(done ? PulseTheme.mint : PulseTheme.secondary).font(PulseTheme.font(size: 18))
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text(title)).font(PulseTheme.font(size: 13, weight: .semibold))
                Text(L10n.text(detail)).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
    }
}
