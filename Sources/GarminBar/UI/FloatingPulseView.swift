import SwiftUI

struct FloatingPulseView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var observedBluetooth: WatchBluetooth
    init(model: AppModel) {
        self.model = model; observedBluetooth = model.bluetooth
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected: MetricKind?

    private var kind: MetricKind? {
        selected.flatMap { model.visibleMetrics.contains($0) ? $0 : nil } ?? model.visibleMetrics.first
    }
    private var accent: Color {
        kind.map { PulseTheme.color($0) } ?? PulseTheme.mint
    }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            hudHeader
            if let kind {
                Button { model.openMetric(kind) } label: {
                    FloatingTelemetryBody(model: model, kind: kind, detailed: model.floatingDetailed)
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityLabel(L10n.text(kind.title) + " · " + L10n.text("查看详情"))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(PulseTheme.secondary)
                    Text(L10n.text("在显示设置中选择指标"))
                        .font(PulseTheme.font(size: 11.5))
                        .foregroundStyle(PulseTheme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Spacer(minLength: 0)
            if !model.visibleMetrics.isEmpty {
                metricDock
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: model.floatingWidth, height: model.floatingHeight)
        .background { hudBackground }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(colorScheme == .dark ? 0.18 : 0.7),
                        PulseTheme.separator.opacity(colorScheme == .dark ? 0.65 : 0.55)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            ).allowsHitTesting(false)
        }
        .preferredColorScheme(model.preferredColorScheme)
        .environment(\.locale, L10n.locale)
    }

    @ViewBuilder private var hudBackground: some View {
        ZStack {
            if reduceTransparency {
                PulseTheme.background
            } else {
                Rectangle().fill(.ultraThinMaterial)
                PulseTheme.background.opacity(colorScheme == .dark ? 0.72 : 0.76)
            }
            RadialGradient(
                colors: [accent.opacity(colorScheme == .dark ? 0.16 : 0.08), Color.clear],
                center: .topLeading,
                startRadius: 8,
                endRadius: 190
            )
            .allowsHitTesting(false)
        }
    }

    private var hudHeader: some View {
        HStack(spacing: 6) {
            StatusDot(active: model.preview || model.bluetooth.isConnected)
                .help(L10n.text(model.preview ? "演示数据" : model.bluetooth.connectionStage(now: model.now).title))
            if let kind {
                MetricIcon(kind: kind, size: 13).foregroundStyle(accent)
                Text(L10n.text(kind.title))
                    .font(PulseTheme.font(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                if let sample = model.metrics[kind] {
                    Text("·").foregroundStyle(PulseTheme.secondary.opacity(0.6))
                    Text(sample.timestamp, format: (kind.isOvernightHRV || sample.timestampIsMeasurement == false) ? .dateTime.month().day() : .dateTime.hour().minute())
                        .font(PulseTheme.font(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(PulseTheme.secondary)
                        .lineLimit(1)
                }
                if model.isStale(kind) {
                    Text(L10n.text("已过期"))
                        .font(PulseTheme.font(size: 9.5, weight: .semibold))
                        .foregroundStyle(PulseTheme.warning)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(PulseTheme.warning.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                }
            } else {
                Text(L10n.text("腕映"))
                    .font(PulseTheme.font(size: 11.5, weight: .semibold))
            }
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                HUDIconButton(
                    symbol: model.floatingDetailed ? "rectangle.compress.vertical" : "chart.xyaxis.line",
                    active: model.floatingDetailed,
                    help: L10n.text(model.floatingDetailed ? "紧凑" : "详细")
                ) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        model.floatingDetailed.toggle()
                    }
                }
                HUDIconButton(symbol: "arrow.up.right", help: L10n.text("查看详情")) {
                    if let kind { model.openMetric(kind) } else { model.openSettings(.overview) }
                }
                HUDIconButton(symbol: "xmark", help: L10n.text("隐藏浮窗")) {
                    model.floatingEnabled = false
                }
            }
        }
    }

    private var metricDock: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.visibleMetrics) { metric in
                    let isSelected = kind == metric
                    let metricColor = PulseTheme.color(metric)
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                            selected = metric
                        }
                    } label: {
                        HStack(spacing: 5) {
                            MetricIcon(kind: metric, size: 12)
                            Text(L10n.text(model.display(metric)))
                                .font(PulseTheme.font(size: 11, weight: isSelected ? .semibold : .medium, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? metricColor : PulseTheme.secondary)
                        .background(
                            isSelected ? metricColor.opacity(colorScheme == .dark ? 0.18 : 0.12) : Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.04),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isSelected ? metricColor.opacity(0.45) : Color.clear, lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text(metric.title))
                    .accessibilityValue(L10n.text(model.display(metric)) + " " + L10n.text(metric.unit))
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    .help(L10n.text(metric.title))
                }
            }
            .padding(.vertical, 1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct HUDIconButton: View {
    let symbol: String
    var active = false
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? PulseTheme.mint : hovered ? Color.primary : PulseTheme.secondary)
                .frame(width: 24, height: 24)
                .background(
                    (active ? PulseTheme.mint.opacity(0.14) : hovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.035)),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct FloatingTelemetryBody: View {
    @ObservedObject var model: AppModel
    let kind: MetricKind
    let detailed: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var series: MetricDaySeries? { model.series(for: kind) }
    private var accent: Color { PulseTheme.color(kind) }
    private var hasSparkline: Bool {
        (kind.isOvernightHRV && kind != .hrvStatus) || kind.timelineKind != nil
    }
    private var progress: Double? {
        guard let value = model.metrics[kind]?.value else { return nil }
        if ["bodyBattery", "stress", "spo2"].contains(kind.rawValue) { return min(1, max(0, value / 100)) }
        if kind == .steps, let goal = model.metrics[MetricKind(rawValue: "daily.dailyStepGoal")!]?.value, goal > 0 {
            return min(1, max(0, value / goal))
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(L10n.text(model.display(kind)))
                        .font(PulseTheme.font(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    Text(L10n.text(kind.unit))
                        .font(PulseTheme.font(size: 11, weight: .medium))
                        .foregroundStyle(PulseTheme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if !detailed && hasSparkline {
                    compactSparkline
                        .frame(width: 104, height: 36)
                }
            }

            if let progress {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.1 : 0.08))
                        Capsule()
                            .fill(LinearGradient(colors: [accent.opacity(0.75), accent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, geometry.size.width * progress))
                    }
                }
                .frame(height: 4)
            }

            if detailed {
                VStack(alignment: .leading, spacing: 8) {
                    if kind.isOvernightHRV {
                        if kind == .hrvStatus {
                            Text(L10n.text(model.detail(kind)))
                                .font(PulseTheme.font(size: 11))
                                .foregroundStyle(PulseTheme.secondary)
                                .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
                        } else {
                            HRVTrendMiniChart(series: series).frame(height: 82)
                        }
                    } else if let canonical = kind.timelineKind {
                        MetricMiniChart(series: series, kind: canonical).equatable().frame(height: 82)
                    } else {
                        Text(L10n.text("当日汇总"))
                            .font(PulseTheme.font(size: 11))
                            .foregroundStyle(PulseTheme.secondary)
                            .frame(maxWidth: .infinity, minHeight: 82)
                    }

                    if let series, !series.values.isEmpty, series.kind.seriesStyle != .bars, kind != .hrvStatus {
                        Divider().opacity(0.5)
                        HStack(spacing: 0) {
                            telemetryStat("最低", value: series.minimum)
                            Divider().frame(height: 22).opacity(0.45)
                            telemetryStat("平均", value: series.mean)
                            Divider().frame(height: 22).opacity(0.45)
                            telemetryStat("最高", value: series.maximum)
                        }
                    }
                }
                .padding(10)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.045 : 0.03),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(PulseTheme.separator.opacity(0.45), lineWidth: 1)
                        .allowsHitTesting(false)
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(L10n.text(model.detail(kind)))
    }

    @ViewBuilder private var compactSparkline: some View {
        if kind.isOvernightHRV {
            HRVTrendMiniChart(series: series)
        } else if let canonical = kind.timelineKind {
            MetricMiniChart(series: series, kind: canonical, axes: false).equatable()
        }
    }

    private func telemetryStat(_ title: String, value: Double?) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text(L10n.text(title))
                .font(PulseTheme.font(size: 9.5, weight: .medium))
                .foregroundStyle(PulseTheme.secondary)
            Text(value.map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "—")
                .font(PulseTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }
}
