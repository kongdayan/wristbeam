#!/usr/bin/env python3
"""Render production SwiftUI views with synthetic preview data; never use an account."""
from pathlib import Path
import subprocess
import tempfile
import argparse
import sys

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('output', nargs='?', type=Path)
parser.add_argument('--compile-only', action='store_true', help='Compile native views without invoking the GPU renderer')
parser.add_argument('--dashboard-layout-only', action='store_true', help='Render and verify mixed four-column dashboard rows and narrow reflow only')
parser.add_argument('--connectiq-layout-only', action='store_true', help='Render installed, discovery, loading, empty and disconnected Connect IQ states')
parser.add_argument('--menu-popover-only', action='store_true', help='Validate compact menu content, states, layout and native actions')
parser.add_argument('--storage-only', action='store_true', help='Render storage review with synthetic receipts and compactable journals')
args = parser.parse_args()
output = args.output or Path(tempfile.mkdtemp(prefix='wristbeam-native-renders-'))
output.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='wristbeam-interface-test-') as temporary:
    stage = Path(temporary)
    sources = sorted((root / 'Sources/GarminBar').rglob('*.swift'))
    sources = [p for p in sources if p.name != 'GarminPulseApp.swift']
    runner = stage / 'Runner.swift'
    runner.write_text(r'''
import AppKit
import SwiftUI
@main struct InterfaceRenderTests {
    @MainActor static func main() throws {
        precondition(PulseRuntime.isPreview)
        _ = NSApplication.shared
        // Initialize AppKit normally even though this is a command-line fixture.
        NSApp.setActivationPolicy(.regular)
        NSApp.finishLaunching()
        let output = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let model = AppModel()
        model.enablePreview()
        if CommandLine.arguments.contains("--storage-only") {
            Task { @MainActor in
                do { try await renderStorageCases(model:model,output:output); exit(0) }
                catch { fputs("Storage layout failed: \(error)\n",stderr); exit(1) }
            }
            RunLoop.main.run()
            return
        }
        if CommandLine.arguments.contains("--menu-popover-only") {
            Task { @MainActor in
                do { try await renderMenuCases(model:model,output:output); exit(0) }
                catch { fputs("Menu layout failed: \(error)\n",stderr); exit(1) }
            }
            RunLoop.main.run()
            return
        }
        if CommandLine.arguments.contains("--connectiq-layout-only") {
            Task { @MainActor in
                do { try await renderConnectIQCases(model:model,output:output); exit(0) }
                catch { fputs("Connect IQ layout failed: \(error)\n",stderr); exit(1) }
            }
            RunLoop.main.run()
            return
        }
        if CommandLine.arguments.contains("--dashboard-layout-only") {
            Task { @MainActor in
                do { try await renderDashboardLayoutCases(model:model,output:output); exit(0) }
                catch { fputs("Dashboard layout failed: \(error)\n",stderr); exit(1) }
            }
            RunLoop.main.run()
            return
        }
        verifyDisclosureHitTargets(output: output)
        model.receive(MetricSample(kind:.watchBattery,value:77,source:"fixture"))
        precondition(model.metrics[.watchBattery]?.value == 77)
        precondition(model.history[.watchBattery] == nil && model.series(for:.watchBattery) == nil)
        precondition(!model.availableMetricKinds.contains(.watchBattery))
        let status = try model.developerQuery("status",arguments:[:]) as! [String:Any]
        precondition((status["watchBattery"] as? [String:Any])?["percent"] as? Double == 77)
        let catalog = try model.developerQuery("catalog",arguments:[:]) as! [String:Any]
        let battery = (catalog["metrics"] as! [[String:Any]]).first { $0["id"] as? String == "watchBattery" }!
        precondition(battery["deviceStatus"] as? Bool == true && battery["timeline"] as? Bool == false)
        print("PASS device battery stays current without health history, selection or timeline")
        model.page = .activities
        model.detailMetric = .heartRate
        model.openSettings(.appearance)
        precondition(model.page == .appearance && model.detailMetric == nil && model.settingsPage == .appearance)
        model.openSettings(.account)
        precondition(model.page == .account && model.detailMetric == nil && model.settingsPage == .appearance)
        precondition(AppPage.navigationPages.allSatisfy { !$0.isSettings })
        print("PASS settings and device links share main-window routing and retain the selected settings category")
        model.autoSync = true; model.cloudSyncEnabled = true; model.autoUpload = true
        model.cloudSyncEnabled = false
        precondition(model.autoSync && !model.autoUpload && !model.cloud.networkEnabled)
        precondition(model.healthStatus == "仅本地" && model.seriesStatus == "仅本地")
        precondition(!model.uploads.automaticSyncEnabled && model.cloud.requestCount == 0)
        model.cloudSyncEnabled = true
        precondition(!model.autoUpload && !model.uploads.automaticSyncEnabled)
        model.cloudSyncEnabled = false
        print("PASS local mode preserves receiving and does not re-enable automatic uploads")
        // Seed only the isolated preview directory; no cloud login or network calls.
        let activityScope = "china:render-fixture"
        let activityStore = GarminActivityStore(root: AppPaths.directory("CloudActivities"), scope: activityScope)
        let activity = GarminActivity(id: "1001", name: "Synthetic morning run", type: "running",
            startTimeGMT: "2026-01-02 02:00:00", startTimeLocal: "2026-01-02 10:00:00",
            statistics: ["duration":1800,"distance":5000,"averageHR":135,"maxHR":152,"calories":320,"aerobicTrainingEffect":2.8,"averageSpeed":2.8,"elevationGain":40,"averageTemperature":20,"waterEstimated":450], fetchedAt:Date())
        var activityIndex = GarminActivityIndex(); activityIndex.activities = [activity]; activityIndex.refreshedAt = Date(); activityIndex.reachedEnd = true
        try activityStore.saveIndex(activityIndex)
        try activityStore.save(GarminActivityDetail(summary:activity, series:[
            GarminActivitySeries(key:"directHeartRate",unit:"bpm",factor:1,values:[100,110,120,nil,130,140,135,145]),
            GarminActivitySeries(key:"directAirTemperature",unit:"celcius",factor:1,values:[20,21,21,22,22,23,22,21]),
            GarminActivitySeries(key:"directElevation",unit:"m",factor:1,values:[100,102,104,105,107,106,108,110]),
            GarminActivitySeries(key:"sumDuration",unit:"s",factor:1,values:[0,60,120,180,240,300,360,420]),
            GarminActivitySeries(key:"directTimestamp",unit:"gmt",factor:0,values:(0..<8).map { 1_767_319_200_000.0 + Double($0) * 60_000 })],
            fetchedAt:Date(),chartPointLimit:1000,chartAvailable:true,
            heartRateZones:[.init(number:1,seconds:300,lowerBPM:90),.init(number:2,seconds:600,lowerBPM:110),.init(number:3,seconds:900,lowerBPM:130)],
            laps:[.init(index:1,statistics:["duration":600,"distance":1500,"averageHR":120]),.init(index:2,statistics:["duration":1200,"distance":3500,"averageHR":140])],unavailableSections:[]))
        AppPreferences.shared.set(GarminPrivateFile.digest(Data(activityScope.utf8)),forKey:"activities.scope.china")
        model.activities.attach(model.cloud)
        let workouts = try model.developerQuery("activities",arguments:[:]) as! [String:Any]
        precondition((workouts["activities"] as! [[String:Any]]).count == 1)
        let workout = try model.developerQuery("activity",arguments:["id":"1001"]) as! [String:Any]
        precondition(workout["detailCached"] as? Bool == true)
        let chart = try model.developerQuery("activity_series",arguments:["id":"1001","metric":"directHeartRate"]) as! [String:Any]
        precondition((chart["values"] as! [Any]).count == 8 && model.cloud.requestCount == 0)
        print("PASS AppModel activity MCP queries read only the selected offline cache")
        for format in [nil, GarminActivityFormat.tcx, .gpx, .original] {
            let panel = ActivityExportPanel.make(id:"1001",format:format)
            let expected = "WristBeam-activity-1001." + (format?.fileExtension ?? "json")
            precondition(panel.nameFieldStringValue == expected && !panel.isExtensionHidden)
        }
        print("PASS native export save panels preserve one JSON/TCX/GPX/ZIP extension")
        // Exercise the actual NSScrollView through list/detail reconstruction, not just model fields.
        let browsingScope = "china:workflow-fixture"
        let browsingStore = GarminActivityStore(root: AppPaths.directory("CloudActivities"), scope: browsingScope)
        var browsingIndex = GarminActivityIndex()
        browsingIndex.activities = [activity] + (1002...1060).map { id in
            GarminActivity(id: String(id), name: "Synthetic run \(id)", type: "running",
                startTimeLocal: "2026-01-02 10:00:00", statistics: ["duration":1800], fetchedAt: Date())
        }
        try browsingStore.saveIndex(browsingIndex)
        if let detail = model.activities.detail("1001") { try browsingStore.save(detail) }
        AppPreferences.shared.set(GarminPrivateFile.digest(Data(browsingScope.utf8)),forKey:"activities.scope.china")
        model.activities.reconcile()
        model.page = .activities; model.detailMetric = nil; model.selectedActivityID = nil
        model.activityBrowsing = ActivityBrowsingState(search:"Synthetic",page:1)
        let navigationHost = NSHostingView(rootView: SettingsRootView(model:model).frame(width:1020,height:768))
        navigationHost.frame = NSRect(x:0,y:0,width:1020,height:768)
        let navigationWindow = NSWindow(contentRect:navigationHost.frame,styleMask:.borderless,backing:.buffered,defer:false)
        navigationWindow.contentView = navigationHost
        func settle() { navigationHost.layoutSubtreeIfNeeded(); RunLoop.main.run(until:Date().addingTimeInterval(0.1)) }
        func descendants(_ view:NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
        func scrollViews(_ view:NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        func contentScroll() -> NSScrollView {
            if let view = descendants(navigationHost).compactMap({ $0 as? ScrollPositionKeeper.Probe }).first(where: { $0.key == model.mainScrollKey && !$0.stopped })?.scroll { return view }
            return scrollViews(navigationHost).max { $0.frame.width < $1.frame.width }!
        }
        func trace(_ message:String) { FileHandle.standardOutput.write(Data((message + "\n").utf8)) }
        func readyForRoute(scrollable:Bool = false) {
            let deadline = Date().addingTimeInterval(8)
            var stable = 0, lastHeight:CGFloat = -1
            while Date() < deadline {
                settle()
                guard let probe = descendants(navigationHost).compactMap({ $0 as? ScrollPositionKeeper.Probe }).first(where: { $0.key == model.mainScrollKey && !$0.stopped }), probe.ready,
                      let view = probe.scroll else { continue }
                let height = view.documentView?.bounds.height ?? 0
                stable = abs(height-lastHeight) < 1 ? stable+1 : 0; lastHeight = height
                if stable >= 2 && (!scrollable || height-view.contentView.bounds.height > 100) { return }
            }
            let view = contentScroll()
            trace("Layout timeout route=\(model.mainScrollKey) document=\(view.documentView?.bounds.height ?? -1) viewport=\(view.contentView.bounds.height)")
            preconditionFailure("Native route did not finish scroll layout")
        }
        func moveDown() -> CGFloat {
            readyForRoute(scrollable:true)
            let view = contentScroll()
            view.contentView.scroll(to:NSPoint(x:0,y:500)); view.reflectScrolledClipView(view.contentView); settle()
            let y = view.contentView.bounds.origin.y
            trace("Scroll fixture route=\(model.mainScrollKey) y=\(y) document=\(view.documentView?.bounds.height ?? -1) viewport=\(view.contentView.bounds.height)")
            precondition(y > 100,"Fixture must scroll before checking restoration")
            return y
        }
        let listY = moveDown()
        let selected = model.activityBrowsing.visible(model.activities.index.activities)[4].id
        model.selectActivity(selected); readyForRoute()
        precondition(contentScroll().contentView.bounds.origin.y < 2,"New activity detail starts at top")
        model.goBack(); readyForRoute(scrollable:true)
        precondition(model.activityBrowsing.search == "Synthetic" && model.activityBrowsing.page == 1)
        trace("Returned list y=\(contentScroll().contentView.bounds.origin.y), expected=\(listY)")
        precondition(abs(contentScroll().contentView.bounds.origin.y-listY) < 3,"Return restores actual list scroll offset")
        model.openSettings(.appearance); readyForRoute()
        precondition(model.page == .appearance && model.settingsPage == .appearance,"Settings route uses the main content")
        precondition(contentScroll().contentView.bounds.origin.y < 2,"New settings category starts at top")
        model.openSettings(.activities); readyForRoute(scrollable:true)
        precondition(abs(contentScroll().contentView.bounds.origin.y-listY) < 3,"Return from inline settings restores list position")
        model.page = .overview
        let dashboardY = moveDown()
        model.openMetric(.heartRate); readyForRoute()
        precondition(contentScroll().contentView.bounds.origin.y < 2,"New metric detail starts at top")
        model.goBack(); readyForRoute(scrollable:true)
        trace("Returned dashboard y=\(contentScroll().contentView.bounds.origin.y), expected=\(dashboardY)")
        precondition(abs(contentScroll().contentView.bounds.origin.y-dashboardY) < 3,"Return restores dashboard offset")
        let modalSheet = NSWindow(contentRect:NSRect(x:0,y:0,width:240,height:120),styleMask:.titled,backing:.buffered,defer:false)
        modalSheet.isReleasedWhenClosed = false
        precondition(NavigationWindowPolicy.allowsNavigation(key:navigationWindow,main:navigationWindow,preferences:nil,modal:nil))
        navigationWindow.beginSheet(modalSheet); settle()
        precondition(modalSheet.sheetParent === navigationWindow,"Fixture must attach a real AppKit sheet")
        precondition(!NavigationWindowPolicy.allowsNavigation(key:modalSheet,main:nil,preferences:nil,modal:nil),"Key sheet alone blocks navigation")
        precondition(!NavigationWindowPolicy.allowsNavigation(key:nil,main:navigationWindow,preferences:nil,modal:nil),"Sheet owner blocks navigation during focus changes")
        precondition(!NavigationWindowPolicy.allowsNavigation(key:nil,main:nil,preferences:navigationWindow,modal:nil),"Preferences sheet also blocks navigation")
        navigationWindow.endSheet(modalSheet); modalSheet.orderOut(nil); settle()
        precondition(NavigationWindowPolicy.allowsNavigation(key:navigationWindow,main:navigationWindow,preferences:nil,modal:nil))
        precondition(!NavigationWindowPolicy.allowsNavigation(key:navigationWindow,main:navigationWindow,preferences:nil,modal:modalSheet))
        print("PASS native sheet-parent, owner-window and application-modal keyboard navigation gates")
        navigationWindow.contentView = nil
        model.selectedActivityID = selected
        model.activityBrowsing = ActivityBrowsingState(search:"Synthetic",page:1)
        AppPreferences.shared.set(GarminPrivateFile.digest(Data("china:empty-workflow-fixture".utf8)),forKey:"activities.scope.china")
        model.activities.reconcile()
        precondition(model.selectedActivityID == nil && model.activityBrowsing == ActivityBrowsingState(),"Changing account clears list/detail context")
        precondition(!model.scrollPositions.offsets.keys.contains { $0.hasPrefix("activity.") || $0 == "page.activities" })
        AppPreferences.shared.set(GarminPrivateFile.digest(Data(browsingScope.utf8)),forKey:"activities.scope.china")
        model.activities.reconcile()
        model.scrollPositions.offsets = [:]; model.activityBrowsing = ActivityBrowsingState()
        print("PASS native list/detail and dashboard/detail scroll restoration, search/page retention and inline settings return")
        Task { @MainActor in
            do { try await renderScenarios(model:model,output:output); exit(0) }
            catch { fputs("Native interface render failed: \(error)\n", stderr); exit(1) }
        }
        RunLoop.main.run()
    }
    @MainActor static func verifyStorageFailureRecovery(model:AppModel) async throws {
        precondition(model.preview && PulseRuntime.isPreview)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("storage-state-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:root) }
        let blocked = root.appendingPathComponent("blocked")
        try Data("synthetic write blocker".utf8).write(to:blocked)
        let store = MetricSeriesStore(directory:blocked), day = GarminHRV.date("2019-01-02")!
        let key = GarminHealthMetrics.calendarDate(day)
        let reading = MetricSample(kind:.heartRate,value:72,source:"fixture",timestamp:day,origin:.watch)
        let series = MetricDaySeries(kind:.heartRate,day:day,points:[.init(timestamp:day,value:72,origin:.watch)],source:"fixture",refreshedAt:day)
        let collection: [MetricKind:MetricDaySeries] = [.heartRate:series]
        model.seriesOwner = "storage-state-fixture"; model.seriesStore = store
        model.history[.heartRate] = [reading]; model.seriesDays[key] = collection
        model.loadedHistoryDays.insert(key); model.historyReadIssues[key] = ["fixtureIssue"]
        let latest = model.metrics[.heartRate]
        await model.saveSeries(collection,day:day)
        precondition(model.pendingChartSaves[key] != nil && model.storageIssues.contains("chartWriteFailed"))
        let revision = model.chartSaveRevisions[key]
        do {
            _ = try await model.performLocalReadingHistoryClear { _ in throw CocoaError(.fileWriteUnknown) }
            preconditionFailure("Expected maintenance failure")
        } catch { }
        precondition(model.seriesStore === store && model.pendingChartSaves[key] != nil)
        precondition(model.chartSaveRevisions[key] == revision && model.history[.heartRate]?.first?.value == 72)
        precondition(model.seriesDays[key]?[.heartRate]?.points.first?.value == 72 && model.loadedHistoryDays.contains(key))
        precondition(model.historyReadIssues[key] == ["fixtureIssue"])
        precondition(model.metrics[.heartRate]?.id == latest?.id)
        precondition(!model.isClearingReadingHistory && !model.isMaintainingLocalStorage && !model.uploads.storageMaintenanceActive)
        // Repair the synthetic disk failure, then verify the retained retry payload really saves.
        try FileManager.default.removeItem(at:blocked)
        await model.saveSeries(model.pendingChartSaves[key]!,day:day)
        precondition(model.pendingChartSaves[key] == nil && !model.storageIssues.contains("chartWriteFailed"))
        let restored = try store.loadChecked(day:day)
        precondition(restored[.heartRate]?.points.first?.value == 72)
        model.pendingChartSaves[key] = collection
        let bytes = try await model.performLocalReadingHistoryClear { _ in 123 }
        precondition(bytes == 123 && model.seriesDays[key] == nil && model.pendingChartSaves[key] == nil)
        precondition(model.chartSaveRevisions[key] == nil && !model.loadedHistoryDays.contains(key))
        precondition(model.metrics[.heartRate]?.id == latest?.id)
        precondition(!model.isMaintainingLocalStorage && !model.uploads.storageMaintenanceActive)
        model.seriesOwner = ""; model.seriesStore = nil
        print("PASS history clear transaction: failed disk write retained across failed cleanup, retry saved; successful cleanup resets history and preserves latest metrics")
    }
    @MainActor static func renderStorageCases(model:AppModel,output:URL) async throws {
        try await verifyStorageFailureRecovery(model:model)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("storage-preview")
        let file = LocalStoragePlan.File(url:root.appendingPathComponent("fixture.fit"),digest:"synthetic",bytes:400000)
        let journal = LocalStoragePlan.Journal(file:.init(url:root.appendingPathComponent("fixture.jsonl"),digest:"synthetic",bytes:450000000),outputDigest:"synthetic",outputBytes:30000000,discarded:2000000)
        let plan = LocalStoragePlan(root:root,ledgerDigest:nil,confirmedJobs:410,protectedJobs:3,fitFiles:[file],journals:[journal],telemetryBytes:455000000,protectedFiles:1)
        for english in [false,true] {
            model.language = english ? .en : .zhHans
            for dark in [false,true] {
                model.appearance = dark ? .dark : .light
                for scale in [1.0,1.6] {
                    model.fontScale = scale
                    let name = "storage-\(english ? "en" : "zh")-\(dark ? "dark" : "light")-\(scale)"
                    var footerSize = CGSize.zero
                    try await render(LocalStorageSheet(model:model,previewPlan:plan,onFooterLayout:{ footerSize = $0 }),name:name,dark:dark,output:output,ready:{ footerSize.height > 0 })
                    precondition(footerSize.height < 120 && footerSize.width <= 513,"Storage footer expanded into scroll content: \(footerSize)")
                    let empty = LocalStoragePlan(root:root,ledgerDigest:nil,confirmedJobs:0,protectedJobs:0,fitFiles:[],journals:[],telemetryBytes:0,protectedFiles:0)
                    try await render(LocalStorageSheet(model:model,previewPlan:empty),name:name+"-empty",dark:dark,output:output)
                    try await render(LocalStorageSheet(model:model,previewPlan:plan,previewMessage:L10n.text("清理未完成，原数据已保留或恢复，请重新检查。")),name:name+"-failed",dark:dark,output:output)
                    try await render(LocalStorageSheet(model:model,previewPlan:plan,previewMessage:L10n.format("已清空本地读数历史，应用目录减少 {0}。新读数继续记录；原文件保留在废纸篓。","42 MB"),previewFinished:true),name:name+"-finished",dark:dark,output:output)
                    model.page = .sync
                    try await renderMainPage(model:model,width:scale > 1 ? 760 : 1020,height:scale > 1 ? 600 : 760,
                                             name:"storage-page-"+name,dark:dark,output:output)
                }
            }
        }
        precondition(model.cloud.requestCount == 0 && !model.bluetooth.sessionActivated)
        print("PASS storage review: ready/empty/failed/finished, normal/large text, both themes and languages; synthetic data only")
    }
    @MainActor static func renderMenuCases(model:AppModel,output:URL) async throws {
        let savedMetrics = model.metrics
        let favorites: Set<MetricKind> = [.bodyBattery,.heartRate,.stress,.steps]
        model.menuMetrics = favorites
        model.bluetooth.isConnected = true
        model.developer.configuration.enabled = false
        for english in [false,true] {
            model.language = english ? .en : .zhHans
            for dark in [false,true] {
                model.appearance = dark ? .dark : .light
                let suffix = "\(english ? "en" : "zh")-\(dark ? "dark" : "light")"
                for state in ["normal","large","large-services","disconnected","missing","empty","overflow","mcp-stopped","storage-error","long-values"] {
                    model.menuMetrics = favorites; model.metrics = savedMetrics
                    model.bluetooth.isConnected = state != "disconnected"
                    model.fontScale = state.hasPrefix("large") ? 1.6 : 1.0
                    model.cloudSyncEnabled = state == "large-services"
                    model.storageIssues = state == "storage-error" ? ["fixture"] : []
                    model.developer.configuration.enabled = ["mcp-stopped","large-services"].contains(state)
                    if state == "missing" { model.metrics.removeAll() }
                    if state == "empty" { model.menuMetrics = [] }
                    if state == "overflow" { model.menuMetrics = Set(MetricKind.allCases.filter { !$0.isDeviceStatus }) }
                    if state == "disconnected" {
                        model.metrics[.heartRate] = MetricSample(kind:.heartRate,value:72,source:"fixture",timestamp:Date().addingTimeInterval(-7200))
                    }
                    if state == "long-values" {
                        model.metrics[.steps] = MetricSample(kind:.steps,value:999999,source:"fixture")
                    }
                    var frames: [String:CGRect] = [:]
                    let name = "menu-\(state)-\(suffix)"
                    try await render(MenuPopover(model:model,onLayout:{ frames = $0 }),name:name,dark:dark,output:output,
                                     ready:{ frames["content"] != nil && frames["dashboard"] != nil })
                    let viewport = frames["content"]!.insetBy(dx:-1,dy:-1)
                    precondition(viewport.width >= 399 && viewport.width <= 482 && viewport.height < 650, "Unbounded menu size: \(viewport)")
                    for (key,frame) in frames {
                        precondition(viewport.contains(frame), "Menu clipped \(key) in \(name): \(frame)")
                    }
                    let metrics = frames.filter { $0.key.hasPrefix("metric-") }.map(\.value)
                    precondition(metrics.count == (state == "empty" ? 0 : 4), "Expected four glance metrics")
                    for row in Dictionary(grouping:metrics,by:{ Int($0.minY.rounded()) }).values {
                        precondition(row.count == 2, "Menu must keep two aligned columns")
                        precondition(abs(row[0].height-row[1].height)<1, "Menu metric heights differ")
                    }
                    let geometry = frames.mapValues { ["x":$0.minX,"y":$0.minY,"width":$0.width,"height":$0.height] }
                    try JSONSerialization.data(withJSONObject:geometry,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent(name+"-layout.json"))
                    print("PASS \(name): all controls contained, aligned columns, no scroll")
                }
            }
        }
        model.fontScale = 1; model.menuMetrics = favorites; model.metrics = savedMetrics
        model.bluetooth.isConnected = true; model.developer.configuration.enabled = false
        try await verifyMenuActions(model:model)
        precondition(model.cloud.requestCount == 0 && !model.bluetooth.sessionActivated && !model.developer.running)
        print("PASS menu states: zero cloud requests, no Bluetooth session, no MCP listener")
    }
    @MainActor static func verifyMenuActions(model:AppModel) async throws {
        var frames: [String:CGRect] = [:], escaped = false
        var opened: AppPage?
        model.onOpenSettings = { opened = $0 }
        let controller = PulseMenuHostingController(rootView:MenuPopover(model:model,onLayout:{ frames = $0 },onDismiss:{ escaped = true }))
        controller.dismissMenu = { escaped = true }
        let host = controller.view
        host.frame = NSRect(origin:.zero,size:host.fittingSize)
        let window = NSWindow(contentRect:host.frame,styleMask:[.titled],backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false; window.contentViewController = controller; window.makeKeyAndOrderFront(nil)
        defer { window.contentView = nil; window.close(); model.onOpenSettings = nil }
        for _ in 0..<20 {
            if frames["dashboard"] != nil { break }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        func click(_ key:String) throws {
            guard let frame = frames[key] else { throw NSError(domain:"MenuActions",code:1,userInfo:[NSLocalizedDescriptionKey:key]) }
            let local = NSPoint(x:frame.midX,y:host.isFlipped ? frame.midY : host.bounds.height-frame.midY)
            let point = host.convert(local,to:nil)
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
                NSApp.postEvent(event,atStart:false)
            }
            while let event = NSApp.nextEvent(matching:.any,until:Date().addingTimeInterval(0.1),inMode:.default,dequeue:true) {
                if event.windowNumber == window.windowNumber { window.sendEvent(event) }
                else { NSApp.sendEvent(event) }
            }
        }
        try click("metric-bodyBattery")
        precondition(opened == .overview && model.detailMetric == .bodyBattery, "Metric button must open its detail")
        let before = model.floatingEnabled
        try click("floating"); precondition(model.floatingEnabled != before, "Floating toggle failed")
        try click("floating"); precondition(model.floatingEnabled == before, "Floating toggle did not restore")
        try click("dashboard"); precondition(opened == .overview && model.detailMetric == nil, "Dashboard route failed")
        let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
            windowNumber:window.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        window.makeFirstResponder(host)
        window.sendEvent(escape)
        precondition(escaped, "Escape must dismiss the menu")
        print("PASS native menu actions: metric detail, dashboard, floating toggle and Escape")
    }
    @MainActor static func renderConnectIQCases(model:AppModel,output:URL) async throws {
        model.openSettings(.connectIQ); model.watchUnitID = "424242"
        for english in [false,true] {
            model.language = english ? .en : .zhHans
            let language = english ? "en" : "zh"
            let names = english ? ["Analog Classic", "Retro", "Field Notes — High Contrast Edition", "Minimal", "Orbit", "Trail"]
                : ["经典指针", "复古数字", "户外记录 · 高对比度长名称版", "极简", "轨道", "山径"]
            let faces = names.enumerated().map { index, name in
                GFDIInstalledWatchFace(unitID:424242,id:String(format:"00000000-0000-0000-0000-%012d",index+1),name:name,
                    version:1,filename:nil,fileSize:UInt64((index+1)*16000),disabled:false,favorite:nil,nativeAppID:nil)
            }
            let inventory = GFDIInstalledWatchFaceInventory(availableSpace:280000,availableSlots:8,apps:faces)
            for dark in [false,true] {
                model.appearance = dark ? .dark : .light
                let theme = dark ? "dark" : "light"
                model.bluetooth.previewWatchFaceInventory(inventory)
                for scope in [0,1] {
                    model.connectIQScope = scope
                    model.fontScale = 1.15
                    try await renderMainPage(model:model,width:1020,height:760,name:"connectiq-\(scope)-\(language)-\(theme)",dark:dark,output:output)
                    model.fontScale = 1.6
                    try await renderMainPage(model:model,width:760,height:600,name:"connectiq-narrow-\(scope)-\(language)-\(theme)",dark:dark,output:output)
                }
                model.connectIQScope = 0; model.fontScale = 1.15
                model.bluetooth.previewWatchFaceInventory(nil,busy:true)
                try await renderMainPage(model:model,width:1020,height:760,name:"connectiq-loading-\(language)-\(theme)",dark:dark,output:output)
                model.bluetooth.previewWatchFaceInventory(.init(availableSpace:280000,availableSlots:8,apps:[]))
                try await renderMainPage(model:model,width:1020,height:760,name:"connectiq-empty-\(language)-\(theme)",dark:dark,output:output)
                model.bluetooth.isConnected = false
                try await renderMainPage(model:model,width:1020,height:760,name:"connectiq-disconnected-\(language)-\(theme)",dark:dark,output:output)
            }
        }
        precondition(model.cloud.requestCount == 0 && !model.bluetooth.sessionActivated)
        print("PASS Connect IQ states render without cloud requests or a Bluetooth session")
    }
    @MainActor static func renderDashboardLayoutCases(model:AppModel,output:URL) async throws {
        model.dashboardGrouped = false
        let metrics: [MetricKind] = [.heartRate,.bodyBattery,.stress,.steps,.hrvNight,.hrvStatus,MetricKind(rawValue:"daily.restingHeartRate")!,.solarIntensity]
        model.dashboardMetrics = Set(metrics)
        model.dashboardOrder = metrics.map(\.rawValue)
        model.dashboardColumns = 4
        for kind in [MetricKind.heartRate,.stress,.hrvNight,.hrvStatus] { model.metricNotes[kind] = "读数已过期" }
        for english in [false,true] {
            model.language = english ? .en : .zhHans
            let language = english ? "en" : "zh"
            for dark in [false,true] {
                model.appearance = dark ? .dark : .light
                let theme = dark ? "dark" : "light"
                for size in [PulseCardSize.compact,.regular,.spacious] {
                    model.fontScale = 1.15; model.cardSize = size
                    try await renderMainPage(model:model,width:1512,height:800,name:"dashboard-four-columns-\(size.rawValue)-\(language)-\(theme)",dark:dark,output:output)
                }
                model.fontScale = 1.6; model.cardSize = .regular
                try await renderMainPage(model:model,width:760,height:600,name:"dashboard-four-reflow-\(language)-\(theme)",dark:dark,output:output)
            }
        }
    }
    @MainActor static func renderScenarios(model:AppModel,output:URL) async throws {
        for english in [false,true] {
            model.language = english ? .en : .zhHans
            let language = english ? "en" : "zh"
            for dark in [false,true] {
                model.appearance = dark ? .dark : .light
                let theme = dark ? "dark" : "light"
                for scale in [1.0,1.6] {
                    model.fontScale = scale
                    try await render(ControlShowcase().frame(width:600).padding(24).background(PulseTheme.background),
                        name:"controls-\(Int(scale*100))-\(language)-\(theme)",dark:dark,output:output)
                    try await render(DashboardStylePanel(model:model),name:"dashboard-style-\(Int(scale*100))-\(language)-\(theme)",dark:dark,output:output)
                }
                for detailed in [false,true] {
                    model.floatingDetailed = detailed
                    for scale in [1.0,1.6] {
                        model.fontScale = scale
                        model.floatingSize = .small
                        model.floatingMetrics = [.bodyBattery,.hrvNight,.heartRate]
                        let name = "floating-\(language)-\(theme)-\(detailed ? "detailed" : "compact")-\(Int(scale*100))"
                        try await render(FloatingPulseView(model:model),name:name,dark:dark,output:output)
                    }
                }
                model.fontScale = 1.6
                for step in WatchSetupStep.allCases {
                    model.bluetooth.isScanning = step == .choose
                    model.bluetooth.isConnecting = step == .confirm
                    model.bluetooth.isConnected = step == .sync
                    model.bluetooth.canSyncFiles = step == .sync
                    try await render(PairingGuide(model:model).padding(24).frame(width:640),name:"pairing-\(step.rawValue)-\(language)-\(theme)",dark:dark,output:output)
                }
                model.bluetooth.isScanning = false; model.bluetooth.isConnecting = false
                model.bluetooth.isConnected = false; model.bluetooth.canSyncFiles = false
                model.fontScale = 1.15
                for page in [AppPage.overview,.activities,.watch,.account,.connectIQ,.sync,.settings,.appearance,.metricSelection,.refresh,.developer,.updates,.about] {
                    model.openSettings(page)
                    model.scrollPositions.offsets[model.mainScrollKey] = 0
                    try await renderMainPage(model:model,width:1020,height:768,name:"page-\(page.rawValue)-\(language)-\(theme)",dark:dark,output:output)
                }
                try await render(SyncPage(model:model,initiallyExpanded:true).padding(24).frame(width:760).background(PulseTheme.background),name:"sync-expanded-\(language)-\(theme)",dark:dark,output:output)
                model.openSettings(.overview)
                let savedDashboardMetrics = model.dashboardMetrics
                let savedDashboardColumns = model.dashboardColumns
                model.dashboardMetrics = [.heartRate,.bodyBattery,.stress]
                model.dashboardColumns = 0
                try await renderMainPage(model:model,width:1512,height:850,name:"dashboard-wide-three-\(language)-\(theme)",dark:dark,output:output)
                model.dashboardMetrics = []
                try await renderMainPage(model:model,width:760,height:600,name:"dashboard-empty-\(language)-\(theme)",dark:dark,output:output)
                model.dashboardMetrics = savedDashboardMetrics
                model.dashboardColumns = savedDashboardColumns
                model.dashboardGrouped = false
                try await renderMainPage(model:model,width:1020,height:768,name:"dashboard-flat-\(language)-\(theme)",dark:dark,output:output)
                let savedNotes = model.metricNotes
                let savedOrder = model.dashboardOrder
                let fourColumnMetrics: [MetricKind] = [.heartRate,.bodyBattery,.stress,.steps,.hrvNight,.hrvStatus,MetricKind(rawValue:"daily.restingHeartRate")!,.solarIntensity]
                model.dashboardMetrics = Set(fourColumnMetrics)
                model.dashboardOrder = fourColumnMetrics.map(\.rawValue)
                model.dashboardColumns = 4
                for kind in [MetricKind.heartRate,.stress,.hrvNight,.hrvStatus] { model.metricNotes[kind] = "读数已过期" }
                try await renderMainPage(model:model,width:1512,height:800,name:"dashboard-four-columns-\(language)-\(theme)",dark:dark,output:output)
                model.metricNotes = savedNotes
                model.dashboardOrder = savedOrder
                model.dashboardMetrics = savedDashboardMetrics
                model.dashboardColumns = savedDashboardColumns
                model.dashboardGrouped = true
                model.fontScale = 1.6
                precondition(!model.cloud.networkEnabled)
                try await render(LoginSheet(model:model),name:"login-controls-\(language)-\(theme)",dark:dark,output:output)
                try await render(MenuPopover(model:model),name:"menu-large-\(language)-\(theme)",dark:dark,output:output)
                try await render(ActivityDownloadsView(library:model.activities),name:"downloads-large-\(language)-\(theme)",dark:dark,output:output)
                try await renderMainPage(model:model,width:760,height:600,name:"dashboard-narrow-\(language)-\(theme)",dark:dark,output:output)
                for page in [AppPage.settings,.appearance,.metricSelection,.refresh,.developer,.updates,.about] {
                    model.openSettings(page)
                    model.scrollPositions.offsets[model.mainScrollKey] = 0
                    try await renderMainPage(model:model,width:760,height:600,name:"preferences-narrow-\(page.rawValue)-\(language)-\(theme)",dark:dark,output:output)
                }
                try await render(SyncPage(model:model,initiallyExpanded:true).padding(24).frame(width:600).background(PulseTheme.background),name:"sync-expanded-narrow-\(language)-\(theme)",dark:dark,output:output)
                model.fontScale = 1.15
                model.activityBrowsing.search = "no-such-fixture"
                model.page = .activities
                try await renderMainPage(model:model,width:1020,height:768,name:"activities-no-results-\(language)-\(theme)",dark:dark,output:output)
                model.activityBrowsing.search = ""
                try await render(FirstConnectionGuide(model:model).padding(24).frame(width:600).background(PulseTheme.background),name:"onboarding-\(language)-\(theme)",dark:dark,output:output)
                try await render(ActivityDownloadsView(library:model.activities),name:"downloads-\(language)-\(theme)",dark:dark,output:output)
                for scale in [1.15,1.6] {
                    model.fontScale = scale
                    var shareReady = false
                    let shareSheet = DashboardShareSheet(model:model,request:DashboardShareRequest(kinds:[.heartRate,.bodyBattery,.stress]),onRendered:{ shareReady = true })
                    let prefix = scale > 1.15 ? "share-sheet-large" : "share-sheet"
                    try await render(shareSheet,name:"\(prefix)-\(language)-\(theme)",dark:dark,output:output,ready:{ shareReady })
                }
                model.fontScale = 1.15
                model.lastLocalSavedAt = Date()
                precondition(model.workflow.transferTitle == "已保存到本机")
                try await render(MenuPopover(model:model),name:"menu-\(language)-\(theme)",dark:dark,output:output)
                model.page = .overview; model.detailMetric = .hrvNight
                try await renderMainPage(model:model,width:1020,height:768,name:"hrv-\(language)-\(theme)",dark:dark,output:output)
                model.detailMetric = nil
                model.page = .activities; model.selectedActivityID = "1001"
                try await renderMainPage(model:model,width:1020,height:768,name:"activity-detail-\(language)-\(theme)",dark:dark,output:output)
                model.selectedActivityID = nil
                if let detail = model.activities.detail("1001") {
                    try await render(ActivityChartsSection(detail:detail).padding(24).frame(width:820),name:"activity-charts-\(language)-\(theme)",dark:dark,output:output)
                    try await render(ActivityZonesSection(detail:detail).padding(24).frame(width:820),name:"activity-zones-\(language)-\(theme)",dark:dark,output:output)
                    try await render(ActivityLapsSection(detail:detail).padding(24).frame(width:820),name:"activity-laps-\(language)-\(theme)",dark:dark,output:output)
                    try await render(ActivityStatisticsSection(statistics:detail.summary.statistics,initiallyExpanded:true).padding(24).frame(width:820),name:"activity-statistics-\(language)-\(theme)",dark:dark,output:output)
                }
            }
        }
        precondition(model.cloud.requestCount == 0)
        // Window management must not mutate the render model's scroll/layout state.
        for english in [false,true] {
            for dark in [false,true] {
                let windowModel = AppModel(); windowModel.enablePreview()
                windowModel.language = english ? .en : .zhHans
                windowModel.appearance = dark ? .dark : .light
                windowModel.openSettings(.settings)
                try await verifyWindowChrome(model:windowModel,dark:dark,output:output,
                    name:"window-chrome-\(english ? "en" : "zh")-\(dark ? "dark" : "light")")
            }
        }
        print("PASS: production-view renders including cached activity detail and Connect IQ; Chinese/English, light/dark, compact/detailed, device battery, HRV, 100%/160% font; no cloud requests")
    }
    @MainActor static func verifyDisclosureHitTargets(output: URL) {
        let fixture = DisclosureInteractionState()
        let host = InteractionHostingView(rootView: DisclosureInteractionFixture(state: fixture))
        host.frame = NSRect(x:0,y:0,width:600,height:400)
        let window = NSWindow(contentRect:host.frame,styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        // Hosted macOS 14 may deny foreground activation to a command-line process.
        // Dispatch to our own window; AppKit still hit-tests the real SwiftUI controls.
        func require(_ condition: Bool, _ message: String) {
            if !condition, let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent("interaction-failure.png"))
                FileHandle.standardOutput.write(Data(("Interaction fixture: active=\(NSApp.isActive) key=\(window.isKeyWindow) bounds=\(host.bounds)\n").utf8))
            }
            precondition(condition, message)
        }
        func settle() { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until:Date().addingTimeInterval(0.1)) }
        func click(_ x:CGFloat,_ yFromTop:CGFloat) {
            settle()
            let local = NSPoint(x:x,y:host.isFlipped ? yFromTop : host.bounds.height - yFromTop)
            let point = host.convert(local,to:nil)
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                    windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
                NSApp.postEvent(event,atStart:false)
            }
            while let event = NSApp.nextEvent(matching:.any,until:Date().addingTimeInterval(0.1),inMode:.default,dequeue:true) {
                if event.windowNumber == window.windowNumber { window.sendEvent(event) }
                else { NSApp.sendEvent(event) }
            }
            settle()
        }
        settle()
        click(480,24)
        require(fixture.expanded,"Disclosure whitespace must expand the section")
        click(480,85)
        require(fixture.contentClicks == 1 && fixture.expanded,"Content buttons must act without collapsing the section")
        click(578,24)
        require(!fixture.expanded,"Chevron must collapse the section")
        click(480,82)
        require(fixture.selected && !fixture.expanded,"Checkbox cell whitespace must toggle without opening the disclosure")
        click(65,24)
        require(fixture.expanded,"Label must expand the section")
        fixture.disabled = true; settle(); click(480,24)
        require(fixture.expanded,"Disabled disclosure must not toggle")
        window.orderOut(nil)
        print("PASS native mouse events: disclosure label, whitespace, chevron, independent content, selection cell and disabled state")
    }
    @MainActor static func verifyWindowChrome(model:AppModel,dark:Bool,output:URL,name:String) async throws {
        let window = PulseSettingsWindow.make(model:model)
        defer { window.contentView = nil; window.close() }
        precondition(window.title == PulseSettingsWindow.title(for:model))
        model.openSettings(.appearance)
        precondition(PulseSettingsWindow.title(for:model) == model.page.title)
        model.openSettings(.settings)
        window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
        window.center(); window.presentMainWindow()
        precondition(NSApp.activationPolicy() == .regular)
        try await Task.sleep(nanoseconds:150_000_000)
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type) else { fatalError("Missing native window button") }
            precondition(!button.isHiddenOrHasHiddenAncestor && button.isEnabled && button.window === window)
            let rect = button.convert(button.bounds,to:nil)
            precondition(rect.width > 0 && rect.height > 0 && rect.minX >= 0 && rect.maxX <= window.frame.width)
        }
        precondition(window.collectionBehavior.contains(.fullScreenPrimary))
        // Capture NSThemeFrame, including native title bar, instead of only NSHostingView.
        guard let frame = window.contentView?.superview else { fatalError("Missing window frame") }
        frame.layoutSubtreeIfNeeded(); frame.displayIfNeeded()
        guard let bitmap = frame.bitmapImageRepForCachingDisplay(in:frame.bounds) else { fatalError("Missing window bitmap") }
        frame.cacheDisplay(in:frame.bounds,to:bitmap)
        guard let data = bitmap.representation(using:.png,properties:[:]) else { fatalError("Window PNG failed") }
        try data.write(to:output.appendingPathComponent(name + ".png"))
        try await writeWindowCapture(window,name:name,output:output)
        let original = window.frame
        let previousScale = model.fontScale
        model.fontScale = 1.6
        window.setFrame(NSRect(origin:original.origin,size:NSSize(width:760,height:600)),display:true)
        precondition(window.frame.width >= 760 && window.frame.width <= 800 &&
                     window.frame.height >= 600 && window.frame.height <= 650,
                     "Native window must remain usable near its compact size")
        print("PASS native compact window frame: \(window.frame.size)")
        try await writeWindowCapture(window,name:name + "-narrow",output:output)
        model.fontScale = previousScale
        window.setFrame(original,display:true)
        window.performZoom(nil)
        try await Task.sleep(nanoseconds:100_000_000)
        precondition(window.frame != original, "Native zoom did not resize the window")
        window.setFrame(original,display:true)
        window.performMiniaturize(nil)
        for _ in 0..<30 {
            if window.isMiniaturized { break }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        precondition(window.isMiniaturized, "Native minimize did not minimize")
        window.deminiaturize(nil)
        for _ in 0..<30 {
            if !window.isMiniaturized { break }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        precondition(!window.isMiniaturized)
        if name == "window-chrome-zh-light" {
            let transition = FullScreenTransitionProbe()
            window.delegate = transition
            window.toggleFullScreen(nil)
            for _ in 0..<100 {
                if transition.entered { break }
                try await Task.sleep(nanoseconds:100_000_000)
            }
            precondition(transition.entered && window.styleMask.contains(.fullScreen), "Native full-screen entry failed")
            window.toggleFullScreen(nil)
            for _ in 0..<100 {
                if transition.exited { break }
                try await Task.sleep(nanoseconds:100_000_000)
            }
            precondition(transition.exited && !window.styleMask.contains(.fullScreen), "Native full-screen exit failed")
            window.delegate = window
            print("PASS native full-screen entry and exit completed")
        }
        window.restoresAccessoryOnClose = true
        window.performClose(nil)
        precondition(!window.isVisible)
        precondition(NSApp.activationPolicy() == .accessory)
        window.presentMainWindow()
        precondition(NSApp.activationPolicy() == .regular)
        precondition(window.isVisible, "Closing must allow the same window to reopen")
        print("PASS \(name): native close, minimize, zoom, reopen, fullscreen capability and complete window capture")
    }
    @MainActor static func render<V:View>(_ view:V,name:String,dark:Bool,output:URL,ready:(() -> Bool)? = nil,captureWindowFrame:Bool = false) async throws {
        let host = NSHostingView(rootView:view.environment(\.colorScheme,dark ? .dark : .light).environment(\.locale,L10n.locale))
        let size = host.fittingSize
        host.frame = NSRect(origin:.zero,size:size)
        let window = NSWindow(contentRect:host.frame,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        // NavigationSplitView can install a toolbar when attached. Re-establish
        // the requested content dimensions after that AppKit layout has settled.
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        // Yield the main actor so view tasks and background PNG encoding can finish.
        try await Task.sleep(nanoseconds:50_000_000)
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        if let ready {
            let deadline = Date().addingTimeInterval(10)
            while !ready() && Date() < deadline { try await Task.sleep(nanoseconds:50_000_000) }
            if !ready() {
                if captureWindowFrame { try await writeWindowCapture(window,name:name + "-not-ready",output:output) }
                throw NSError(domain:"NativePreview",code:1,userInfo:[NSLocalizedDescriptionKey:"Native preview did not become ready: \(name)"])
            }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        host.layoutSubtreeIfNeeded()
        if name.hasPrefix("page-") || name.hasPrefix("preferences-narrow-") {
            print("LAYOUT \(name) host=\(host.frame) bounds=\(host.bounds) window=\(window.frame) fitting=\(host.fittingSize)")
        }
        if captureWindowFrame {
            try await writeWindowCapture(window,name:name,output:output)
            print("PASS \(name): visible native window capture")
            return
        }
        try autoreleasepool {
            let captureView: NSView = host
            guard let bitmap = captureView.bitmapImageRepForCachingDisplay(in:captureView.bounds) else { fatalError("Render failed: \(name)") }
            captureView.cacheDisplay(in:captureView.bounds,to:bitmap)
            guard let data = bitmap.representation(using:.png,properties:[:]) else { fatalError("PNG failed") }
            if name.hasPrefix("share-sheet-") {
                precondition((bitmap.colorAt(x: 5, y: 5)?.alphaComponent ?? 0) > 0.99, "Share sheet must have an opaque readable surface")
            }
            precondition(bitmap.pixelsWide >= 280 && bitmap.pixelsHigh >= 130 && data.count > 2500, "Unexpectedly small render for \(name): \(bitmap.pixelsWide)x\(bitmap.pixelsHigh), \(data.count) bytes")
            try data.write(to:output.appendingPathComponent(name + ".png"))
            print("PASS \(name): \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")
        }
    }
    @MainActor static func renderMainPage(model:AppModel,width:CGFloat,height:CGFloat,name:String,dark:Bool,output:URL) async throws {
        var frames: [String:CGRect] = [:]
        defer {
            let geometry = frames.mapValues { ["x":Double($0.minX),"y":Double($0.minY),"width":Double($0.width),"height":Double($0.height)] }
            if let data = try? JSONSerialization.data(withJSONObject:geometry,options:[.prettyPrinted,.sortedKeys]) {
                try? data.write(to:output.appendingPathComponent(name + "-layout.json"))
            }
        }
        let view = SettingsRootView(model:model,onLayout:{ frames.merge($0,uniquingKeysWith:{ _, latest in latest }) }).frame(width:width,height:height)
        try await render(view,name:name,dark:dark,output:output,ready:{
            guard frames["app-brand"] != nil, let list = frames["sidebar-list"], let row = frames["sidebar-selection"] else { return false }
            return list.insetBy(dx:-1,dy:-1).contains(row)
        },captureWindowFrame:true)
        let viewport = CGRect(x:0,y:0,width:width,height:height).insetBy(dx:-1,dy:-1)
        let identifiers = model.page.isSettings ? ["app-brand","page-title"] : ["app-brand"]
        for identifier in identifiers {
            guard let frame = frames[identifier] else { fatalError("Missing layout marker \(identifier) in \(name)") }
            precondition(frame.width > 0 && frame.height > 0 && viewport.contains(frame), "Clipped \(identifier) in \(name): \(frame)")
        }
        precondition(frames["sidebar-list"]!.insetBy(dx:-1,dy:-1).contains(frames["sidebar-selection"]!), "Selected sidebar row is clipped in \(name)")
        if name.hasPrefix("dashboard-four-columns-") {
            let kinds = model.dashboardVisibleMetrics
            let telemetry = kinds.filter { MetricLayout.hasTelemetry(kind: $0, series: model.series(for: $0)) }
            let tiles = kinds.filter { !MetricLayout.hasTelemetry(kind: $0, series: model.series(for: $0)) }
            precondition(kinds.count == 8, "Fixture must retain eight selected metrics")
            for tier in [telemetry, tiles] {
                let cards = tier.compactMap { frames["metric-card-" + $0.rawValue] }
                precondition(cards.count == tier.count, "Missing tier layout markers")
                let rows = Dictionary(grouping: cards, by: { Int($0.minY.rounded()) })
                for row in rows.values {
                    precondition(row.allSatisfy { abs($0.minY-row[0].minY) <= 1.5 && abs($0.maxY-row[0].maxY) <= 1.5 }, "Tier edges differ: \(row)")
                }
                if tier == telemetry {
                    let top = cards.map(\.minY).min()!
                    precondition(cards.filter { abs($0.minY-top) < 1 }.count == 4, "Expected four telemetry columns")
                }
            }
            let tileFrame = frames["metric-card-" + tiles[0].rawValue]!
            let chartFrames = telemetry.compactMap { frames["metric-card-" + $0.rawValue] }
            precondition(tileFrame.height < chartFrames[0].height * 0.65, "KPI tile must remain compact")
            precondition(tileFrame.minY >= chartFrames.map(\.maxY).max()! - 1, "KPI and telemetry tiers overlap")
            print("PASS \(name): four-column telemetry and separate compact KPI rows have aligned edges")
        }
    }
    @MainActor static func writeWindowCapture(_ window:NSWindow,name:String,output:URL) async throws {
        precondition(PulseRuntime.isPreview && window.isVisible)
        window.displayIfNeeded()
        try await Task.sleep(nanoseconds:100_000_000)
        let file = output.appendingPathComponent(name + ".png")
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("wristbeam-window-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at:scratch) }
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
        capture.arguments = ["-x","-o","-l",String(window.windowNumber),scratch.path]
        capture.standardOutput = FileHandle.nullDevice
        capture.standardError = FileHandle.nullDevice
        try capture.run()
        for _ in 0..<100 {
            if !capture.isRunning { break }
            try await Task.sleep(nanoseconds:50_000_000)
        }
        if capture.isRunning { capture.terminate(); throw NSError(domain:"NativeWindowCapture",code:1,userInfo:[NSLocalizedDescriptionKey:"Window capture timed out: \(name)"]) }
        guard capture.terminationStatus == 0, let data = try? Data(contentsOf:scratch),
              data.count > 5000, NSBitmapImageRep(data:data) != nil else {
            throw NSError(domain:"NativeWindowCapture",code:2,userInfo:[NSLocalizedDescriptionKey:"WindowServer could not capture the synthetic window: \(name)"])
        }
        try data.write(to:file,options:.atomic)
    }
}
@MainActor final class InteractionHostingView: NSHostingView<DisclosureInteractionFixture> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
@MainActor final class FullScreenTransitionProbe: NSObject, NSWindowDelegate {
    var entered = false
    var exited = false
    func windowDidEnterFullScreen(_ notification:Notification) { entered = true }
    func windowDidExitFullScreen(_ notification:Notification) { exited = true }
}
@MainActor final class DisclosureInteractionState: ObservableObject {
    @Published var expanded = false
    @Published var disabled = false
    @Published var selected = false
    var contentClicks = 0
}
struct DisclosureInteractionFixture: View {
    @ObservedObject var state: DisclosureInteractionState
    var body: some View {
        VStack(spacing:12) {
        PulseDisclosure("Sync settings",isExpanded:$state.expanded) {
            Button { state.contentClicks += 1 } label: {
                Text("Content action").frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(PulseRowButtonStyle())
        }
        Toggle("Selection",isOn:$state.selected).labelsHidden().toggleStyle(PulseSelectionToggleStyle())
        }.disabled(state.disabled).frame(width:600,height:400,alignment:.topLeading)
    }
}
struct ControlShowcase: View {
    @State private var enabled = true
    @State private var selection = 0
    @State private var text = ""
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            PreferenceBlock(title:"外观与阅读") {
                PreferenceLine(title:"颜色模式") {
                    PulseMenuPicker("颜色模式",selection:$selection,choices:[
                        .init(L10n.text("跟随系统"),0), .init(L10n.text("浅色"),1), .init(L10n.text("深色"),2)])
                }
                PreferenceLine(title:"自动检查新版本") { Toggle("",isOn:$enabled).toggleStyle(.switch).labelsHidden() }
                PreferenceLine(title:"客户端名称") { TextField(L10n.text("客户端名称"),text:$text).textFieldStyle(.roundedBorder) }
            }
            PulseFlowLayout {
                Button(L10n.text("接收手表数据")) {}.buttonStyle(PulseButtonStyle(prominent:true))
                Button(L10n.text("导出暂存数据")) {}
                Button(L10n.text("撤销访问"),role:.destructive) {}
                Button(L10n.text("下载并升级")) {}.disabled(true)
            }
            PulseDisclosure(L10n.text("连接详情"),initiallyExpanded:true) {
                Toggle(L10n.text("按类别分组"),isOn:$enabled).toggleStyle(.checkbox)
                ProgressView(value:0.65).accessibilityLabel(L10n.text("下载更新"))
                PulseNotice(text:"文件同步结束后即可升级。",symbol:"info.circle")
            }
        }.font(PulseTheme.font(size:13)).controlSize(.regular).buttonStyle(PulseButtonStyle()).tint(PulseTheme.mint)
    }
}
''')
    binary = stage / 'render-interface'
    command = ['swiftc', '-swift-version', '5', '-o', str(binary), *map(str, sources), str(runner)]
    subprocess.run([sys.executable, str(root / 'scripts/ci-metrics.py'), 'measure', '--name', 'interface-compile',
                    '--output', str(output / 'interface-compile-timing.json'), '--', *command], check=True, cwd=root)
    if args.compile_only:
        print('PASS: native views compiled; GPU rendering explicitly not executed')
    else:
        subprocess.run([sys.executable, str(root / 'scripts/ci-metrics.py'), 'measure', '--name', 'interface-render',
                        '--output', str(output / 'interface-render-timing.json'), '--', str(binary), str(output), '--preview',
                        *(['--dashboard-layout-only'] if args.dashboard_layout_only else []),
                        *(['--connectiq-layout-only'] if args.connectiq_layout_only else []),
                        *(['--menu-popover-only'] if args.menu_popover_only else []),
                        *(['--storage-only'] if args.storage_only else [])], check=True, cwd=root)
