import AppKit
import SwiftUI
import Combine

@main
enum GarminPulseMain {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--verify-localization") {
            guard L10n.verifyPackagedResources() else { fputs("Packaged localization failed\n", stderr); exit(1) }
            print("PASS packaged English, Chinese, system language and repeated switching")
            return
        }
        if CommandLine.arguments.contains("--verify-developer") {
            Task { @MainActor in
                do { try await DeveloperSelfTest.run(); print("PASS packaged local credentials, clipboard, listener and MCP authentication"); exit(0) }
                catch { fputs("Packaged developer check failed: \(error.localizedDescription)\n", stderr); exit(1) }
            }
            RunLoop.main.run(); return
        }
        if PulseLocalControl.handleCommandLine() { return }
        AppPreferences.shared.prepareSetupDefaults()
        let app = NSApplication.shared
        let delegate = PulseAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(PulseRuntime.isPreview ? .regular : .accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class PulseAppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSPopoverDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var lastMenuPresentation: MenuBarPresentation?
    private var settingsWindow: PulseSettingsWindow?
    private var floatingPanel: NSPanel?
    private var subscriptions: Set<AnyCancellable> = []
    private var controlObserver: NSObjectProtocol?
    private var menuAppearanceObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if PulseRuntime.isPreview { model.enablePreview() }
        model.onOpenSettings = { [weak self] page in self?.showSettings(page) }
        model.onFloatingChange = { [weak self] enabled in self?.setFloating(enabled) }
        model.onFloatingLayoutChange = { [weak self] in
            guard let self, self.model.floatingEnabled else { return }; self.setFloating(true)
        }
        model.onAppearanceChange = { [weak self] in self?.applyAppearance() }
        model.onShowMenu = { [weak self] in
            guard let self else { return }
            if self.model.preview { self.settingsWindow?.orderOut(nil); self.floatingPanel?.orderOut(nil) }
            self.togglePopover(nil)
        }
        model.onQuit = { NSApplication.shared.terminate(nil) }
        configureApplicationMenu()
        model.updater.canInstall = { [weak self] in self?.model.hasActiveFileOperations == false && self?.model.preview == false }
        model.updater.onConfirmation = { [weak self] in self?.confirmUpdate() }
        controlObserver = DistributedNotificationCenter.default().addObserver(forName: PulseLocalControl.notification, object: nil, queue: .main) { [weak self] notification in
            guard let command = notification.userInfo?["command"] as? String,
                  let request = notification.userInfo?["request"] as? String, UUID(uuidString: request) != nil else { return }
            Task { @MainActor [weak self] in
                guard let self, !self.model.preview else { return }
                if command == "recent" { self.model.syncRecentActivity() }
                else if command == "sync" { self.model.syncNow() }
                else if command == "scan" { self.model.bluetooth.beginPairing() }
                else if command == "reconnect" { self.model.bluetooth.reconnectSaved() }
                else if command == "retry-protocol" { self.model.bluetooth.retryProtocol() }
                else if command == "forget-watch" { self.model.bluetooth.forgetSavedWatch() }
                else if command == "capture-watch-requests" { self.model.bluetooth.requestCapture.start() }
                else if command == "stop-watch-capture" { self.model.bluetooth.requestCapture.stop() }
                else if command == "refresh-weather" { self.model.weather.refresh() }
                else if command == "refresh-metrics" { self.model.refreshMetricsNow() }
                else if command == "show-menu" { if self.popover?.isShown != true { self.togglePopover(nil) } }
                else if command == "review-storage" { self.model.openSettings(.sync); self.model.showLocalStorageReview = true }
                else if command == "connect", let rawID = notification.userInfo?["watchID"] as? String, let id = UUID(uuidString: rawID),
                        self.model.bluetooth.nearby.contains(where: { $0.id == id && $0.offersGarmin && Date().timeIntervalSince($0.lastSeen) < 45 }) { self.model.bluetooth.connect(id) }
                else { return }
                self.model.lastControlRequest = request
                self.model.writeRuntimeState()
            }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self; button.action = #selector(togglePopover(_:))
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
        // Child views observe their own models. The native shell coalesces only
        // its inexpensive projection; it never rebroadcasts child changes to SwiftUI.
        Publishers.MergeMany([model.objectWillChange.eraseToAnyPublisher(),
            model.bluetooth.objectWillChange.eraseToAnyPublisher(), model.cloud.objectWillChange.eraseToAnyPublisher(),
            model.uploads.objectWillChange.eraseToAnyPublisher()])
            .receive(on: RunLoop.main).throttle(for: .milliseconds(50), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] in
                guard let self else { return }
                self.refreshStatusItem()
                let title = PulseSettingsWindow.title(for: self.model)
                if self.settingsWindow?.title != title { self.settingsWindow?.title = title }
                if self.popover?.isShown == true { self.resizeMenuPopover() }
            }.store(in: &subscriptions)
        menuAppearanceObserver = DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.refreshStatusItem() }
        }
        refreshStatusItem()
        if model.floatingEnabled { setFloating(true) }
        showSettings(.overview)
        if model.preview {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.exportPreviewWindow()
                let windows = NSApp.windows.map { ["title": $0.title, "visible": $0.isVisible, "frame": NSStringFromRect($0.frame)] as [String: Any] }
                if let data = try? JSONSerialization.data(withJSONObject: windows) {
                    try? GarminPrivateFile.write(data, to: AppPaths.directory("Showcase").appendingPathComponent("window-geometry.json"))
                }
            }
        }
        model.bluetooth.connectAutomaticallyAtLaunch()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.didWakeNotification, object: nil)
        if !model.preview {
            Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                await self?.model.updater.check(automatic: true)
            }
            Timer.publish(every: 3600, on: .main, in: .common).autoconnect().sink { [weak self] _ in Task { await self?.model.updater.check(automatic: true) } }.store(in: &subscriptions)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(.overview); return true
    }

    private func refreshStatusItem() {
        guard let button = statusItem?.button else { return }
        let selected = model.menuVisibleMetrics
        let presentation = MenuBarPresentation(readings: selected.prefix(5).map { .init(kind: $0, value: model.display($0)) },
            additionalCount: max(0, selected.count - 5), accessibilityText: model.menuAccessibilityText,
            dark: button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        guard presentation != lastMenuPresentation else { return }
        lastMenuPresentation = presentation
        let title = NSMutableAttributedString(string: "")
        for reading in presentation.readings {
            let kind = reading.kind
            if title.length > 0 { title.append(NSAttributedString(string: "  ")) }
            let attachment = NSTextAttachment()
            let glyph = MetricIconArtwork.menuImage(for: kind, appearance: button.effectiveAppearance)
            attachment.image = glyph
            attachment.bounds = NSRect(x: 0, y: -2.5, width: glyph.size.width, height: glyph.size.height)
            title.append(NSAttributedString(attachment: attachment))
            title.append(NSAttributedString(string: "\u{2009}\(reading.value)"))
        }
        if selected.count > 5 { title.append(NSAttributedString(string: "  +\(selected.count - 5)")) }
        title.addAttributes([.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor], range: NSRange(location: 0, length: title.length))
        button.attributedTitle = title
        button.image = selected.isEmpty ? NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "WristBeam") : nil
        button.toolTip = presentation.accessibilityText
        button.setAccessibilityLabel(presentation.accessibilityText)
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let destination = PulseWidgetLink.destination(url), let kind = MetricKind(rawValue: destination.metricID) {
                model.openMetric(kind, day: destination.day)
                break
            }
        }
    }

    private func makeMenuPopover() -> NSPopover {
        if let popover { return popover }
        let created = NSPopover(); created.behavior = .transient; created.delegate = self
        let controller = PulseMenuHostingController(rootView: MenuPopover(model: model, onDismiss: { [weak self] in
            self?.popover?.performClose(nil)
        }))
        controller.dismissMenu = { [weak self] in self?.popover?.performClose(nil) }
        created.contentViewController = controller
        created.appearance = model.appearance == .system ? nil : NSAppearance(named: model.appearance == .light ? .aqua : .darkAqua)
        popover = created
        return created
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        let popover = makeMenuPopover()
        if popover.isShown { popover.performClose(sender) }
        else {
            resizeMenuPopover()
            if model.preview { captureShowcase(button, name: "menu-bar.png") }
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.title = "WristBeam Menu"
            if model.preview {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, let popover = self.popover, popover.isShown, let view = popover.contentViewController?.view else { return }
                    view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
                    self.captureShowcase(view, name: "menu-popup.png")
                }
            }
        }
    }

    func popoverDidShow(_ notification: Notification) {
        model.menuPresented = popover?.isShown == true && popover?.contentViewController?.view.window?.isVisible == true
        model.menuPopoverSize = popover?.contentSize ?? .zero
        model.writeRuntimeState()
    }

    func popoverDidClose(_ notification: Notification) {
        model.menuPresented = false
        model.writeRuntimeState()
    }

    private func resizeMenuPopover() {
        guard let popover, let view = popover.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        if abs(popover.contentSize.width - size.width) > 1 || abs(popover.contentSize.height - size.height) > 1 {
            popover.contentSize = size
        }
        model.menuPopoverSize = popover.contentSize
    }

    private func captureShowcase(_ view: NSView, name: String) {
        guard model.preview, view.bounds.width > 0, view.bounds.height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 3), pixelsHigh: Int(view.bounds.height * 3), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let data = bitmap.representation(using: .png, properties: [:]) {
            try? GarminPrivateFile.write(data, to: AppPaths.directory("Showcase").appendingPathComponent(name))
        }
    }

    @objc private func exportPreviewWindow() {
        guard model.preview, let view = settingsWindow?.contentView else { return }
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        captureShowcase(view, name: "window.png")
        if let floating = floatingPanel?.contentView, floatingPanel?.isVisible == true { captureShowcase(floating, name: "floating.png") }
    }

    func showSettings(_ page: AppPage) {
        popover?.performClose(nil)
        model.detailMetric = nil
        if page.isSettings { model.settingsPage = page }
        model.page = page
        if settingsWindow == nil {
            let window = PulseSettingsWindow.make(model: model)
            if model.preview, let screen = NSScreen.screens.first {
                window.setFrameOrigin(NSPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.maxY - window.frame.height - 60))
            } else { window.center() }
            if model.preview { window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.onPreviewSnapshot = { [weak self] in self?.exportPreviewWindow() } }
            else { window.setFrameAutosaveName("GarminPulseSettings") }
            settingsWindow = window
        }
        applyAppearance(); settingsWindow?.presentMainWindow()
    }

    @objc private func openPreferences() { model.openSettings(model.settingsPage) }
    @objc private func openAbout() { model.openSettings(.about) }

    private func configureApplicationMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        menu.addItem(appItem)
        let appMenu = NSMenu(title: "WristBeam")
        let about = NSMenuItem(title: L10n.text("关于") + " " + L10n.text("腕映"), action: #selector(openAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: L10n.text("设置") + "…", action: #selector(openPreferences), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: L10n.text("退出"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        let editMenu = NSMenu(title: L10n.text("编辑"))
        for (title, action, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            editMenu.addItem(NSMenuItem(title: L10n.text(title), action: Selector(action), keyEquivalent: key))
        }
        editItem.submenu = editMenu
        let navigationItem = NSMenuItem()
        let navigation = NSMenu(title: L10n.text("前往"))
        for (index, page) in AppPage.navigationPages.enumerated() {
            let item = NSMenuItem(title: L10n.text(page.title), action: #selector(navigateToPage(_:)), keyEquivalent: String(index + 1))
            item.target = self; item.tag = index; navigation.addItem(item)
        }
        navigation.addItem(.separator())
        for (title, action, key) in [("返回", #selector(goBack), "["), ("刷新当前页面", #selector(refreshPage), "r"), ("搜索运动", #selector(searchActivities), "f")] {
            let item = NSMenuItem(title: L10n.text(title), action: action, keyEquivalent: key)
            item.target = self; navigation.addItem(item)
        }
        navigationItem.submenu = navigation; menu.addItem(navigationItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: L10n.text("窗口"))
        for (title, action, key) in [("关闭窗口", #selector(NSWindow.performClose(_:)), "w"),
                                      ("最小化", #selector(NSWindow.performMiniaturize(_:)), "m"),
                                      ("缩放", #selector(NSWindow.performZoom(_:)), "")] {
            windowMenu.addItem(NSMenuItem(title: L10n.text(title), action: action, keyEquivalent: key))
        }
        let fullScreen = NSMenuItem(title: L10n.text("切换全屏"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        windowMenu.addItem(fullScreen)
        windowMenu.addItem(.separator())
        let reopen = NSMenuItem(title: L10n.text("腕映"), action: #selector(reopenMainWindow), keyEquivalent: "0")
        reopen.target = self; windowMenu.addItem(reopen)
        windowItem.submenu = windowMenu; menu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = menu
    }

    @objc private func reopenMainWindow() { showSettings(model.page) }

    @objc private func navigateToPage(_ item: NSMenuItem) {
        guard AppPage.navigationPages.indices.contains(item.tag) else { return }
        model.openSettings(AppPage.navigationPages[item.tag])
    }
    @objc private func goBack() { model.goBack() }
    @objc private func refreshPage() { model.refreshCurrentPage() }
    @objc private func searchActivities() { model.activitySearchRequest += 1 }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard NavigationWindowPolicy.allowsNavigation(key: NSApp.keyWindow, main: settingsWindow,
            preferences: nil, modal: NSApp.modalWindow) else { return false }
        let mainActive = settingsWindow?.isKeyWindow == true
        switch menuItem.action {
        case #selector(goBack): return mainActive && model.canGoBack
        case #selector(searchActivities): return mainActive && model.page == .activities && model.selectedActivityID == nil && model.detailMetric == nil
        case #selector(refreshPage):
            guard mainActive, !model.preview else { return false }
            if model.page == .activities { return model.activities.online && !model.activities.busy }
            if model.page == .sync { return !model.bluetooth.isTransferringFiles }
            return (model.page == .overview || model.detailMetric != nil) && !model.isRefreshingHealth
        default: return true
        }
    }

    func setFloating(_ enabled: Bool) {
        if !enabled { floatingPanel?.orderOut(nil); return }
        if floatingPanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: model.floatingWidth, height: model.floatingHeight), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.title = "WristBeam 浮动指标"
            panel.isFloatingPanel = true; panel.level = .floating
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true; panel.hidesOnDeactivate = false
            panel.contentView = NSHostingView(rootView: FloatingPulseView(model: model))
            if let screen = NSScreen.main {
                panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - model.floatingWidth - 30, y: screen.visibleFrame.maxY - model.floatingHeight - 30))
            }
            panel.setFrameAutosaveName("GarminPulseFloating")
            floatingPanel = panel
        }
        if let panel = floatingPanel, abs(panel.frame.height - model.floatingHeight) > 0.5 || abs(panel.frame.width - model.floatingWidth) > 0.5 {
            panel.setFrame(NSRect(x: panel.frame.minX, y: panel.frame.maxY - model.floatingHeight, width: model.floatingWidth, height: model.floatingHeight), display: true)
        }
        applyAppearance()
        floatingPanel?.orderFrontRegardless()
    }

    @objc private func wokeUp() { model.resumeAfterWake() }

    private func confirmUpdate() {
        guard let release = model.updater.release, model.updater.available, !model.updater.isInstalling else { return }
        showSettings(.updates)
        guard let window = settingsWindow, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = L10n.format("发现新版本 {0}", release.tagName)
        alert.informativeText = L10n.text(model.updater.installable ? "确认后下载并校验安装包，完成后自动重启。账户授权、显示设置和本地数据会保留。" : "此版本没有适合本机的安装包，请在 GitHub 查看详情。")
        alert.addButton(withTitle: L10n.text(model.updater.installable ? "下载并升级" : "查看版本说明"))
        alert.addButton(withTitle: L10n.text("稍后"))
        alert.addButton(withTitle: L10n.text("跳过此版本"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn {
                if self.model.updater.installable { Task { await self.model.updater.installConfirmed() } }
                else { NSWorkspace.shared.open(release.htmlURL) }
            } else if response == .alertThirdButtonReturn { self.model.updater.skipVersion() }
        }
    }

    private func applyAppearance() {
        let appearance = model.appearance == .system ? nil : NSAppearance(named: model.appearance == .light ? .aqua : .darkAqua)
        settingsWindow?.appearance = appearance; settingsWindow?.title = PulseSettingsWindow.title(for: model); floatingPanel?.appearance = appearance
        configureApplicationMenu()
        popover?.appearance = appearance
        refreshStatusItem()
        floatingPanel?.title = L10n.text("WristBeam 浮动指标")
    }
}
