import SwiftUI
import AppKit

struct SyncPage: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    @ObservedObject private var observedCloud: GarminChinaCloud
    @ObservedObject private var observedUploads: GarminUploadQueue
    @State private var showSettings: Bool
    @State private var showFiles: Bool
    init(model: AppModel, initiallyExpanded: Bool = false) {
        observedBluetooth = model.bluetooth; observedCloud = model.cloud; observedUploads = model.uploads
        self.model = model
        _showSettings = State(initialValue: initiallyExpanded)
        _showFiles = State(initialValue: initiallyExpanded)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            overviewCard
            groupedDetailsCard
        }
        .font(PulseTheme.font(size: 13))
        .sheet(isPresented: $model.showLocalStorageReview) { LocalStorageSheet(model: model) }
    }

    private var overviewCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        statusHeading
                        Spacer(minLength: 8)
                        HStack(spacing: 8) { receiveAction; uploadAction }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        statusHeading
                        PulseFlowLayout(spacing: 8) { receiveAction; uploadAction }
                    }
                }
                if model.bluetooth.isTransferringFiles || model.uploads.isSyncing {
                    ProgressView().controlSize(.small)
                }
                if !model.storageIssues.isEmpty {
                    Button(L10n.text("重试本地存储")) { model.retryLocalStorage() }.buttonStyle(PulseButtonStyle())
                }
                Divider().opacity(0.55)
                SyncProgressView(model: model, embedded: true)
                Divider().opacity(0.55)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        localSummaryLabel
                        Spacer(minLength: 8)
                        storageActions
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        localSummaryLabel
                        storageActions
                    }
                }
                if model.isExportingLocalData {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L10n.text("正在导出本地数据…")).font(PulseTheme.font(size: 11.5)).foregroundStyle(PulseTheme.secondary)
                    }
                }
                if !model.localExportStatus.isEmpty { PulseNotice(text: model.localExportStatus) }
                if let directory = model.uploads.watchedDirectory {
                    HStack(spacing: 10) {
                        Label(L10n.text("自动同步：\(directory.lastPathComponent)"), systemImage: "folder.badge.gearshape")
                            .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.mint)
                        Spacer()
                        Button(L10n.text("停止文件夹同步")) { model.uploads.stopWatching() }
                            .buttonStyle(PulseButtonStyle(compact: true))
                    }
                }
            }
        }
    }

    private var statusHeading: some View {
        Label(L10n.text(model.workflow.summary), systemImage: model.storageIssues.isEmpty ? "externaldrive" : "exclamationmark.triangle")
            .font(PulseTheme.font(size: 17, weight: .semibold))
            .foregroundStyle(model.storageIssues.isEmpty ? Color.primary : PulseTheme.warning)
    }

    private var localSummaryLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.format("{0} 份原始文件 · {1} 天读数 · {2}", String(model.localDataSummary.fitFiles), String(model.localDataSummary.telemetryDays), model.localDataSummary.sizeText))
                .font(PulseTheme.font(size: 12, weight: .medium))
                .monospacedDigit()
            Text(L10n.text("暂存不会自动删除。导出包含原始 FIT 和手表读数 CSV。"))
                .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
        }
    }

    private var storageActions: some View {
        HStack(spacing: 8) {
            Button(L10n.text("核对与清理…")) { model.showLocalStorageReview = true }
                .buttonStyle(PulseButtonStyle())
                .disabled(model.hasActiveFileOperations)
            Menu {
                Button(L10n.text("导出暂存数据")) { model.exportLocalData() }
                    .disabled(model.preview || model.isExportingLocalData || model.isMaintainingLocalStorage)
                Button(L10n.text("打开本地数据")) { NSWorkspace.shared.open(AppPaths.root) }
                Divider()
                Button(L10n.text("导入原始 FIT")) { model.importFIT() }.disabled(model.preview)
                Button(L10n.text("同步 FIT 文件夹")) { model.watchFITFolder() }.disabled(model.preview)
                Button(L10n.text("同步最近一次运动")) { model.syncRecentActivity() }
                    .disabled(model.preview || !model.bluetooth.canSyncFiles)
            } label: {
                Label(L10n.text("更多操作"), systemImage: "ellipsis.circle")
                    .font(PulseTheme.font(size: 12, weight: .medium))
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1).allowsHitTesting(false))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var groupedDetailsCard: some View {
        PulseCard(padding: 6) {
            VStack(alignment: .leading, spacing: 0) {
                PulseDisclosure(L10n.text("同步设置"), isExpanded: $showSettings, embedded: true) {
                    SyncSetupGuide(model: model)
                }
                Divider().padding(.horizontal, 10).opacity(0.55)
                PulseDisclosure(L10n.text("文件与上传记录"), isExpanded: $showFiles, embedded: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.uploads.visibleJobs.isEmpty {
                            Text(L10n.text("暂无原始文件，连接手表接收数据或导入 FIT。"))
                                .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                        } else {
                            ForEach(model.uploads.visibleJobs.prefix(12)) { job in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(L10n.text(job.dataType.label)).font(PulseTheme.font(size: 12, weight: .medium)).help(job.originalName)
                                        Spacer()
                                        Text(L10n.text(!model.cloudSyncEnabled && !job.state.isComplete ? "已保存到本机" : job.state.label))
                                            .foregroundStyle(job.state.isComplete ? PulseTheme.mint : PulseTheme.secondary)
                                    }
                                    HStack(spacing: 8) {
                                        Text(job.createdAt, style: .date).foregroundStyle(PulseTheme.secondary)
                                        if model.cloudSyncEnabled && !job.detail.isEmpty {
                                            Text("·").foregroundStyle(PulseTheme.secondary)
                                            Text(L10n.text(job.detail)).foregroundStyle(PulseTheme.secondary).lineLimit(1)
                                        }
                                    }
                                    if model.cloudSyncEnabled, job.dataType == .activity, job.state.isComplete,
                                       let id = job.cloudStatus?.activityID, !id.isEmpty, id.allSatisfy({ $0.isNumber }),
                                       let url = URL(string: "https://connect.\(model.cloud.region.domain)/modern/activity/\(id)") {
                                        Link(L10n.text("在\(model.cloud.region.title)查看运动 ↗"), destination: url)
                                    }
                                }
                                .font(PulseTheme.font(size: 11))
                                .padding(.vertical, 6)
                                if job.id != model.uploads.visibleJobs.prefix(12).last?.id {
                                    Divider().opacity(0.45)
                                }
                            }
                        }
                    }
                }
                Divider().padding(.horizontal, 10).opacity(0.55)
                PulseDisclosure(L10n.text("诊断与日志"), embedded: true) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L10n.text("手表：\(model.bluetooth.transferStatus)"))
                        if model.cloudSyncEnabled { Text(L10n.text(model.uploads.status)) }
                        HStack(spacing: 8) {
                            Button(L10n.text("刷新存储信息")) { model.refreshLocalDataSummary() }
                                .buttonStyle(PulseButtonStyle(compact: true))
                                .disabled(model.isReadingLocalStorage)
                            if model.isReadingLocalStorage { ProgressView().controlSize(.small).accessibilityLabel(L10n.text("正在读取存储信息…")) }
                        }
                        ForEach(model.events.prefix(25)) { event in
                            HStack(alignment: .top, spacing: 12) {
                                Text(event.date, style: .time).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                                Text(L10n.text(event.message)).textSelection(.enabled)
                            }
                        }
                    }.font(PulseTheme.font(size: 11))
                }
            }
        }
    }

    private var receiveAction: some View {
        Button { model.bluetooth.canSyncFiles ? model.syncNow() : model.openSettings(.watch) } label: {
            Label(L10n.text(model.bluetooth.canSyncFiles ? "接收手表数据" : "连接手表"), systemImage: "applewatch")
        }.buttonStyle(PulseButtonStyle(prominent: true))
            .disabled(model.preview || model.bluetooth.isTransferringFiles || model.isMaintainingLocalStorage)
    }

    @ViewBuilder private var uploadAction: some View {
        if model.cloudSyncEnabled {
            if model.cloud.isAuthenticated {
                if model.uploads.pendingCount > 0 || model.uploads.isSyncing {
                    Button(L10n.text("上传暂存文件")) { model.uploadStoredFiles() }
                        .buttonStyle(PulseButtonStyle())
                        .disabled(model.preview || model.uploads.isSyncing)
                }
            } else {
                Button(L10n.text("连接账户")) { model.openSettings(.account) }.buttonStyle(PulseButtonStyle())
            }
        }
    }
}
