import AppKit
import SwiftUI

/// Shared vector artwork stays crisp in a 14-point status item and larger cards.
enum MetricIconArtwork {
    private static var cache: [String: NSImage] = [:]

    static func image(for kind: MetricKind) -> NSImage {
        let key = symbolName(for: kind)
        if let image = cache[key] { return image }
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        let image = resolvedSymbol(primary: key, fallback: kind.category.symbol, config: config)
        image.isTemplate = true
        cache[key] = image
        return image
    }

    static func symbolName(for kind: MetricKind) -> String {
        switch kind.rawValue {
        case "bodyBattery": return "bolt.batteryblock.fill"
        case "daily.bodyBatteryHighestValue": return "battery.100"
        case "daily.bodyBatteryLowestValue": return "battery.25"
        case "daily.bodyBatteryChargedValue": return "arrow.up.right.circle.fill"
        case "daily.bodyBatteryDrainedValue": return "arrow.down.right.circle.fill"
        case "steps": return "shoeprints.fill"
        case "daily.dailyStepGoal": return "target"
        case "daily.totalDistanceMeters": return "map.fill"
        case "daily.restingHeartRate": return "heart.circle.fill"
        case "daily.lastSevenDaysAvgRestingHeartRate": return "heart.text.square.fill"
        case "daily.minHeartRate": return "arrow.down.heart.fill"
        case "daily.maxHeartRate": return "arrow.up.heart.fill"
        case "hrv": return "dot.radiowaves.left.and.right"
        case "hrv.lastNight": return "waveform.path.ecg"
        case "hrv.weeklyAverage": return "chart.line.uptrend.xyaxis"
        case "hrv.lastNightHigh": return "bolt.heart.fill"
        case "hrv.status": return "checkmark.seal.fill"
        case "stress", "daily.averageStressLevel": return "gauge.medium"
        case "daily.maxStressLevel": return "exclamationmark.triangle.fill"
        case "daily.restStressDuration", "daily.restStressPercentage": return "leaf.fill"
        case "daily.lowStressDuration", "daily.lowStressPercentage": return "wind"
        case "daily.mediumStressDuration", "daily.mediumStressPercentage": return "flame"
        case "daily.highStressDuration", "daily.highStressPercentage": return "flame.fill"
        case "daily.activityStressDuration", "daily.activityStressPercentage": return "figure.run"
        case "daily.uncategorizedStressDuration", "daily.uncategorizedStressPercentage": return "questionmark.circle"
        case "daily.sleepingSeconds": return "bed.double.fill"
        case "daily.sedentarySeconds": return "chair.lounge.fill"
        case "daily.highlyActiveSeconds": return "bolt.fill"
        case "daily.activeKilocalories": return "flame.fill"
        case "daily.bmrKilocalories": return "flame"
        case "daily.netRemainingKilocalories": return "scalemass.fill"
        case "daily.floorsDescended": return "arrow.down.forward"
        case "daily.userFloorsAscendedGoal": return "flag.fill"
        case "daily.moderateIntensityMinutes": return "figure.walk"
        case "daily.vigorousIntensityMinutes": return "figure.highintensity.intervaltraining"
        case "daily.intensityMinutesGoal": return "target"
        case "daily.averageSpo2", "daily.lowestSpo2": return "drop.fill"
        case "daily.avgWakingRespirationValue", "daily.highestRespirationValue", "daily.lowestRespirationValue": return "lungs.fill"
        default:
            return kind.symbol == "chart.bar.fill" ? kind.category.symbol : kind.symbol
        }
    }

    private static func resolvedSymbol(primary: String, fallback: String, config: NSImage.SymbolConfiguration) -> NSImage {
        if let img = NSImage(systemSymbolName: primary, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            return img
        }
        if let img = NSImage(systemSymbolName: fallback, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            return img
        }
        return NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
    }

    /// Text attachments do not inherit template-image tinting. Render each SF Symbol
    /// at its natural aspect ratio inside a 14pt optical height box so menu bar items
    /// stay sharp and match macOS system icons without stretching.
    static func menuImage(for kind: MetricKind, appearance: NSAppearance) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        let glyph = resolvedSymbol(primary: symbolName(for: kind), fallback: kind.category.symbol, config: config)
        let natural = glyph.size
        let targetHeight: CGFloat = 14
        let aspect = (natural.height > 0 && natural.width > 0) ? (natural.width / natural.height) : 1
        let fittedHeight = min(targetHeight, max(12, natural.height))
        let fittedWidth = max(12, min(18, (fittedHeight * aspect).rounded(.toNearestOrAwayFromZero)))
        let canvasSize = NSSize(width: fittedWidth, height: targetHeight)
        let drawHeight = min(targetHeight, fittedWidth / max(0.2, aspect))
        let drawWidth = drawHeight * aspect
        let drawRect = NSRect(
            x: (canvasSize.width - drawWidth) / 2,
            y: (canvasSize.height - drawHeight) / 2,
            width: drawWidth,
            height: drawHeight
        )
        var ink = NSColor.black
        appearance.performAsCurrentDrawingAppearance {
            ink = NSColor.labelColor.usingColorSpace(.deviceRGB) ?? .black
        }
        return NSImage(size: canvasSize, flipped: false) { rect in
            glyph.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
            ink.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
    }
}

struct MetricIcon: View {
    let kind: MetricKind
    var size: CGFloat = 18
    var body: some View {
        Image(nsImage: MetricIconArtwork.image(for: kind)).resizable().scaledToFit()
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
