#!/usr/bin/env python3
"""Render synthetic main pages in hidden accessory windows; never activate the app.

The harness stages AppStorage with an isolated temporary data root and in-memory
preferences. Production views and layout calculations are compiled unmodified.
All children are bounded, waited for, and removed with the temporary directory.
"""
from pathlib import Path
import argparse
import os
import platform
import signal
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('output', type=Path)
args = parser.parse_args()
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
runner_source = r'''
import AppKit
import SwiftUI

@main struct TitaniumRenderTests {
    @MainActor static func main() {
        precondition(PulseRuntime.isPreview)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let model = AppModel()
        model.language = .zhHans
        model.enablePreview()
        model.dashboardGrouped = false
        model.dashboardColumns = 4
        model.cardSize = .regular
        let kinds: [MetricKind] = [.heartRate, .bodyBattery, .stress, .steps, .hrvNight,
            .solarIntensity, MetricKind(rawValue: "respiration")!, MetricKind(rawValue: "spo2")!,
            .hrvStatus, MetricKind(rawValue: "daily.restingHeartRate")!, .sunlightMinutes]
        model.dashboardMetrics = Set(kinds)
        model.dashboardOrder = kinds.map(\.rawValue)
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        Task { @MainActor in
            do {
                try seedActivities(model)
                try await page(model, .overview, 1600, 960, "01_overview_wide_light", false, output)
                try await page(model, .overview, 1600, 960, "02_overview_wide_dark", true, output)
                try await page(model, .overview, 1120, 860, "03_overview_narrow_light", false, output)
                try await page(model, .activities, 1600, 960, "04_activities_wide_light", false, output)
                try await page(model, .watch, 1600, 960, "05_device_wide_light", false, output)
                try await page(model, .sync, 1600, 960, "06_sync_wide_light", false, output)
                try await page(model, .metricSelection, 1600, 960, "07_metrics_wide_light", false, output)
                // Regression coverage beyond the seven review images.
                model.cardSize = .spacious
                try await page(model, .overview, 1600, 960, "08_overview_spacious_four", false, output)
                model.dashboardColumns = 0; model.cardSize = .compact
                try await page(model, .overview, 1920, 960, "09_overview_auto_five", false, output)
                model.fontScale = 1.6; model.cardSize = .spacious; model.dashboardColumns = 4
                try await page(model, .overview, 760, 860, "10_overview_large_text", true, output)
                model.fontScale = 1.15; model.cardSize = .regular
                model.dashboardMetrics = [.heartRate]
                try await page(model, .overview, 1600, 960, "11_overview_single_card", false, output)
                model.dashboardMetrics = Set(kinds); model.dashboardGrouped = true
                try await page(model, .overview, 1600, 960, "12_overview_grouped", false, output)
                model.language = .en
                try await page(model, .overview, 1120, 860, "13_overview_english", true, output)
                model.language = .zhHans
                try await capture(DashboardStylePanel(model: model).fixedSize(), size: nil,
                    name: "14_display_style", dark: false, output: output)
                model.dashboardGrouped = false; model.cardSize = .spacious
                model.metricNotes[.heartRate] = "读数已过期"
                model.metricNotes[.hrvStatus] = "读数已过期"
                try await page(model, .overview, 1600, 960, "15_overview_stale", false, output)
                precondition(model.cloud.requestCount == 0)
                precondition(NSApp.windows.allSatisfy { !$0.isVisible && !$0.isKeyWindow })
                print("PASS: accessory-only offscreen rendering; zero cloud requests or visible windows")
                fflush(stdout)
                exit(0)
            } catch {
                fputs("Offscreen render failed: \(error)\n", stderr)
                exit(1)
            }
        }
        RunLoop.main.run()
    }

    @MainActor static func seedActivities(_ model: AppModel) throws {
        let scope = "china:titanium-synthetic-fixture"
        precondition(model.cloud.region == .china)
        let store = GarminActivityStore(root: AppPaths.directory("CloudActivities"), scope: scope)
        var index = GarminActivityIndex()
        for i in 0..<7 {
            let names = ["Synthetic tempo run", "Synthetic endurance ride", "Synthetic trail run"]
            let statistics: [String: Double] = ["duration": 2400 + Double(i) * 300, "distance": 6000 + Double(i) * 400, "averageHR": 138]
            let activity = GarminActivity(id: String(1001 + i), name: names[i % 3],
                type: i % 3 == 1 ? "cycling" : "running", startTimeLocal: "2026-12-0\(8 - i) 07:30:00",
                statistics: statistics, fetchedAt: Date())
            index.activities.append(activity)
        }
        index.refreshedAt = Date(); index.reachedEnd = true
        try store.saveIndex(index)
        AppPreferences.shared.set(GarminPrivateFile.digest(Data(scope.utf8)), forKey: "activities.scope.china")
        model.activities.attach(model.cloud)
        precondition(model.activities.index.activities.count == 7)
    }

    @MainActor static func page(_ model: AppModel, _ page: AppPage, _ width: CGFloat, _ height: CGFloat,
                                _ name: String, _ dark: Bool, _ output: URL) async throws {
        model.openSettings(page)
        model.appearance = dark ? .dark : .light
        var frames: [String: CGRect] = [:]
        let view = SettingsRootView(model: model, onLayout: { frames = $0 })
        try await capture(view, size: CGSize(width: width, height: height), name: name, dark: dark, output: output)
        let geometry = frames.mapValues { ["x": $0.minX, "y": $0.minY, "width": $0.width, "height": $0.height] }
        try JSONSerialization.data(withJSONObject: geometry, options: [.sortedKeys, .prettyPrinted])
            .write(to: output.appendingPathComponent(name + "-layout.json"))
        let content = frames["page-content"]!
        let maximum = page == .overview || page == .activities ? PulseLayout.dashboardMaximumWidth : PulseLayout.contentMaximumWidth
        precondition(abs(content.width - min(width - (frames["sidebar-list"]?.width ?? 0) - 49, maximum)) < 2, "Content does not fill its ceiling: \(name)")
        if page == .overview {
            for key in ["dashboard-heading", "dashboard-connections", "dashboard-actions"] {
                let frame = frames[key]!
                precondition(frame.minX >= content.minX - 1 && frame.maxX <= content.maxX + 1, "Header clips: \(key), \(name)")
            }
            if name.contains("wide") {
                precondition(abs(frames["dashboard-heading"]!.midY - frames["dashboard-actions"]!.midY) < 2, "Wide command bar must be a single row")
            }
            let cards = frames.filter { $0.key.hasPrefix("metric-card-") }.map(\.value)
            precondition(!cards.isEmpty, "Missing card geometry: \(name)")
            for card in cards {
                precondition(card.width > 0 && card.minX >= 0 && card.maxX <= width + 1, "Horizontal clipping: \(name)")
            }
            let top = cards.map(\.minY).min()!
            let firstRow = cards.filter { abs($0.minY - top) < 1 }
            if name.contains("wide") || name.contains("spacious_four") {
                precondition(firstRow.count == 4, "Expected four telemetry columns: \(name), got \(firstRow.count)")
            }
            if name.contains("auto_five") { precondition(firstRow.count == 5) }
            if name.contains("single_card") { precondition(cards.count == 1 && cards[0].width <= PulseLayout.metricMaximumWidth + 1) }
            for row in Dictionary(grouping: cards, by: { Int($0.minY.rounded()) }).values {
                precondition(row.allSatisfy { abs($0.height - row[0].height) < 1 }, "Jagged tier: \(name)")
            }
            if !model.dashboardGrouped && cards.count > 1 {
                if let tile = frames["metric-card-hrv.status"], let telemetry = frames["metric-card-heartRate"] {
                precondition(tile.height < telemetry.height * 0.65, "KPI tile must be compact")
                if let sunlight = frames["metric-card-sunlightMinutes"] { precondition(abs(sunlight.height - tile.height) < 1) }
                precondition(tile.minY >= cards.filter { $0.height > tile.height + 1 }.map(\.maxY).max()! - 1)
                }
            }
            print("PASS layout \(name): first row \(firstRow.count) columns, aligned tiers")
        }
    }

    @MainActor static func capture<V: View>(_ view: V, size: CGSize?, name: String, dark: Bool, output: URL) async throws {
        precondition(NSApp.activationPolicy() == .accessory)
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light)
            .environment(\.locale, L10n.locale))
        let size = size ?? host.fittingSize
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        // Never order or activate this window. Main-actor yields allow SwiftUI's
        // geometry preferences and Canvas draws to settle inside the hidden host.
        for _ in 0..<8 {
            window.setContentSize(size)
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        precondition(!window.isVisible && !window.isKeyWindow)
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("No bitmap") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        // Cache at the display's native scale, export at the requested pixel size.
        guard let source = bitmap.cgImage,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("No export context") }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(origin: .zero, size: size))
        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("No PNG") }
        precondition(data.count > 5000)
        try data.write(to: output.appendingPathComponent(name + ".png"))
        print("PASS render \(name): \(Int(size.width))x\(Int(size.height)), hidden=true")
    }
}
'''
def run_bounded(command, timeout, **kwargs):
    process = subprocess.Popen(command, start_new_session=True, **kwargs)
    try:
        returncode = process.wait(timeout=timeout)
        if returncode:
            raise subprocess.CalledProcessError(returncode, command)
    except BaseException:
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()
        raise


with tempfile.TemporaryDirectory(prefix='wristbeam-titanium-offscreen-') as temporary:
    stage = Path(temporary)
    sources = sorted((root / 'Sources/GarminBar').rglob('*.swift'))
    sources = [p for p in sources if p.name not in ('GarminPulseApp.swift', 'AppStorage.swift')]
    storage = (root / 'Sources/GarminBar/Models/AppStorage.swift').read_text()
    storage = storage.replace('private let defaults = UserDefaults.standard', 'private let defaults = RenderPreferences()')
    storage = storage.replace('FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]',
                              'URL(fileURLWithPath: ProcessInfo.processInfo.environment["WRISTBEAM_RENDER_ROOT"]!, isDirectory: true)')
    storage += r'''
// In-memory preferences confined to this disposable renderer.
private final class RenderPreferences {
    private var domains: [String: [String: Any]] = [:]
    func persistentDomain(forName name: String) -> [String: Any]? { domains[name] }
    func setPersistentDomain(_ values: [String: Any], forName name: String) { domains[name] = values }
    func synchronize() { }
}
'''
    storage_file = stage / 'AppStorage.swift'
    storage_file.write_text(storage)
    runner = stage / 'Runner.swift'
    runner.write_text(runner_source)
    binary = stage / 'titanium-render'
    run_bounded(['swiftc', '-j', '4', '-swift-version', '5', '-target', f'{platform.machine()}-apple-macos13.0', '-o', str(binary), *map(str, sources), str(storage_file), str(runner)],
                   cwd=root, timeout=300)
    environment = dict(os.environ, WRISTBEAM_RENDER_ROOT=str(stage / 'data'))
    run_bounded([str(binary), str(output), '--preview'], cwd=root, env=environment, timeout=120)
