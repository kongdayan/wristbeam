import AppKit
import SwiftUI

struct BluetoothPermissionGuide: View {
    @ObservedObject var bluetooth: WatchBluetooth
    private var title: String {
        switch bluetooth.access {
        case .notDetermined: return "连接前，先允许蓝牙"
        case .allowed: return "蓝牙访问已允许"
        case .denied: return "蓝牙访问已关闭"
        case .restricted: return "蓝牙访问受到系统限制"
        }
    }
    private var detail: String {
        switch bluetooth.access {
        case .notDetermined: return "蓝牙用于查找你选择的手表、接收实时指标和原始文件。点击下方连接按钮后，macOS 才会请求权限；请选择“允许”。"
        case .allowed: return bluetooth.sessionActivated ? "已允许本机访问蓝牙。只连接你选择的手表；可随时断开或在系统设置中关闭访问。" : "系统权限已允许，但尚未开始扫描或连接。准备好后，再点击下方按钮。"
        case .denied: return "请打开“系统设置 → 隐私与安全性 → 蓝牙”，允许 WristBeam 访问，再返回此页重试。你仍可登录设备账号查看云端记录。"
        case .restricted: return "此 Mac 的系统策略限制了蓝牙访问。请联系设备管理员；你仍可使用设备账号和原始 FIT 导入。"
        }
    }
    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(L10n.text(title), systemImage: bluetooth.access == .allowed ? "checkmark.shield" : "lock.shield")
                    .font(PulseTheme.font(size: 17, weight: .semibold)).foregroundStyle(PulseTheme.mint)
                Text(L10n.text(detail)).font(PulseTheme.font(size: 13)).foregroundStyle(PulseTheme.secondary).lineSpacing(4)
                if bluetooth.access == .denied {
                    Button(L10n.text("打开蓝牙隐私设置")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!)
                    }.buttonStyle(PulseButtonStyle())
                }
                if bluetooth.managerState == 4 {
                    Text(L10n.text("Mac 蓝牙当前关闭。请在系统蓝牙设置中开启，再返回此页连接。"))
                        .font(PulseTheme.font(size: 13)).foregroundStyle(.orange)
                    Button(L10n.text("打开系统蓝牙设置")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                    }.buttonStyle(PulseButtonStyle())
                }
            }
        }
    }
}

struct BackgroundConnectionGuide: View {
    @ObservedObject var bluetooth: WatchBluetooth
    var body: some View {
        VStack(spacing: 0) {
            PreferenceLine(title: "启动时连接已配对手表", note: "默认关闭。完成授权和首次配对后，可主动开启；以后启动只恢复已保存的手表，不会弹出首次授权。") {
                Toggle("", isOn: $bluetooth.connectsOnLaunch).labelsHidden()
                    .disabled(bluetooth.access != .allowed || !bluetooth.hasSavedWatch)
            }
            PreferenceLine(title: "连接后断线自动重连", note: "只恢复本次主动建立的连接。手动断开后停止重连；关闭主窗口仍在菜单栏运行，退出应用或 Mac 休眠会暂停同步。", showDivider: false) {
                Toggle("", isOn: $bluetooth.autoReconnect).labelsHidden()
            }
        }.toggleStyle(.switch)
    }
}

struct FirstConnectionGuide: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(PulseTheme.font(size: 18, weight: .semibold))
                        .foregroundStyle(PulseTheme.mint)
                        .frame(width: 36, height: 36)
                        .background(PulseTheme.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.text("从你想看的数据开始")).font(PulseTheme.font(size: 18, weight: .semibold))
                        Text(L10n.text("连接手表看实时读数，连接设备账号看历史记录。任选一种，也可以一起使用。"))
                            .font(PulseTheme.font(size: 13)).foregroundStyle(PulseTheme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 14) { watchPath; cloudPath }
                    VStack(alignment: .leading, spacing: 14) { watchPath; cloudPath }
                }
            }
        }
    }
    private var watchPath: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "applewatch")
                    .font(PulseTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(PulseTheme.mint)
                Text(L10n.text("实时读数")).font(PulseTheme.font(size: 14, weight: .semibold))
            }
            Text(L10n.text("通过蓝牙接收数据，无需云账号。"))
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(L10n.text("连接手表")) { model.openSettings(.watch) }
                .buttonStyle(PulseButtonStyle(prominent: true)).tint(PulseTheme.mint).foregroundStyle(PulseTheme.onAccent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PulseTheme.mint.opacity(colorScheme == .dark ? 0.08 : 0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PulseTheme.mint.opacity(0.28), lineWidth: 1).allowsHitTesting(false))
    }
    private var cloudPath: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cloud")
                    .font(PulseTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(PulseTheme.secondary)
                Text(L10n.text("历史与运动")).font(PulseTheme.font(size: 14, weight: .semibold))
            }
            Text(L10n.text("读取云端健康和运动，下载后可离线查看。"))
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(L10n.text("连接设备账号")) { model.openSettings(.account) }
                .buttonStyle(PulseButtonStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PulseTheme.separator.opacity(0.75), lineWidth: 1).allowsHitTesting(false))
    }
}

struct SyncSetupGuide: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    init(model: AppModel) {
        self.model = model; observedBluetooth = model.bluetooth; observedCloud = model.cloud
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("接收手表数据不需要云账号。原始 FIT 和实时读数暂存在本机，云同步可在设备账号中开启。"))
                .font(PulseTheme.font(size: 13)).foregroundStyle(PulseTheme.secondary).lineSpacing(4)
            VStack(spacing: 0) {
                PreferenceLine(title: !model.cloudSyncEnabled ? "仅本地" : model.cloud.isAuthenticated ? "当前目标：\(model.cloud.region.title)" : "登录后可选择云端补传") {
                    Button(L10n.text("设备账号")) { model.openSettings(.account) }
                }
                PreferenceLine(title: "自动接收手表文件") { Toggle("", isOn: $model.autoSync).labelsHidden() }
                if model.cloudSyncEnabled {
                    PreferenceLine(title: "自动上传暂存文件") {
                        Toggle("", isOn: $model.autoUpload).labelsHidden().disabled(!model.cloud.isAuthenticated)
                    }
                }
                PreferenceLine(title: "检查新文件的间隔", showDivider: false) {
                    PulseMenuPicker("检查新文件的间隔", selection: $model.syncInterval,
                        choices: [.init(L10n.text("5 分钟"), 5), .init(L10n.text("15 分钟"), 15), .init(L10n.text("30 分钟"), 30)])
                        .disabled(!model.autoSync)
                }
            }
            Text(L10n.text("自动接收只负责下载到 Mac。云上传单独控制，也可以稍后手动上传暂存文件。"))
                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary).lineSpacing(4)
            if !model.bluetooth.canSyncFiles {
                Button(L10n.text("按引导连接手表")) { model.openSettings(.watch) }
            }
        }.font(PulseTheme.font(size: 13)).toggleStyle(.switch).buttonStyle(PulseButtonStyle())
    }
}
