import SwiftUI

struct SyncProgressView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var observedUploads: GarminUploadQueue
    init(model: AppModel, embedded: Bool = false) {
        self.model = model; observedBluetooth = model.bluetooth; observedCloud = model.cloud; observedUploads = model.uploads
        self.embedded = embedded
    }
    var embedded = false
    var body: some View {
        if embedded {
            pipeline
        } else {
            PulseCard { pipeline }
        }
    }
    private var pipeline: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("数据流向")).font(PulseTheme.font(size: 13, weight: .semibold)).foregroundStyle(PulseTheme.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    watch
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(PulseTheme.secondary.opacity(0.7)).padding(.top, 3)
                    local
                    Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(PulseTheme.secondary.opacity(0.7)).padding(.top, 3)
                    cloud
                }
                VStack(alignment: .leading, spacing: 12) { watch; local; cloud }
            }
        }
    }
    private var watch: some View { stage("手表", model.workflow.connectionTitle, date(model.lastReceivedAt), "applewatch", model.bluetooth.isConnected) }
    private var local: some View {
        let countSummary = L10n.format("{0} 份原始文件 · {1}", String(model.localDataSummary.fitFiles), model.localDataSummary.sizeText)
        let detail = model.localDataSummary.fitFiles > 0 ? countSummary : date(model.lastLocalSavedAt)
        return stage("本地", model.workflow.storageTitle, detail, "externaldrive", model.workflow.hasLocalData && !model.workflow.storageFailed)
    }
    private var cloud: some View {
        stage("云端", model.cloudSyncEnabled ? model.workflow.accountTitle : "未启用", model.cloudSyncEnabled ? model.workflow.transferTitle : "仅本地", "cloud", model.workflow.cloudActive)
    }
    private func date(_ value: Date?) -> String { value?.formatted(.dateTime.month().day().hour().minute().locale(L10n.locale)) ?? "—" }
    private func stage(_ title: String, _ status: String, _ detail: String, _ symbol: String, _ active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L10n.text(title), systemImage: symbol).font(PulseTheme.font(size: 13, weight: .semibold)).foregroundStyle(active ? PulseTheme.mint : PulseTheme.secondary)
            Text(L10n.text(status)).font(PulseTheme.font(size: 12))
            Text(L10n.text(detail)).font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
