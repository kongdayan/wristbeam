import SwiftUI
import Charts

struct HRVTrendMiniChart: View {
    let series: MetricDaySeries?
    var body: some View {
        VStack(spacing: 3) {
            Canvas { context, size in
                guard let series, let first = series.points.first, let last = series.points.last else { return }
                let values = series.points.compactMap(\.value)
                let low = max(0, (values.min() ?? 0) - 5), high = (values.max() ?? 1) + 5
                let duration = max(86400, last.timestamp.timeIntervalSince(first.timestamp))
                var path = Path(), previous: Date?
                for point in series.points {
                    guard let value = point.value else { previous = nil; continue }
                    let xy = CGPoint(x: point.timestamp.timeIntervalSince(first.timestamp) / duration * size.width, y: size.height - (value - low) / max(1, high - low) * size.height)
                    if let previous, point.timestamp.timeIntervalSince(previous) < 129600 { path.addLine(to: xy) } else { path.move(to: xy) }
                    context.fill(Path(ellipseIn: CGRect(x: xy.x - 2, y: xy.y - 2, width: 4, height: 4)), with: .color(PulseTheme.mint))
                    previous = point.timestamp
                }
                context.stroke(path, with: .color(PulseTheme.mint), lineWidth: 1.5)
            }
            HStack {
                if let first = series?.points.first { Text(first.timestamp, format: .dateTime.month().day()) }
                Spacer()
                if let last = series?.points.last { Text(last.timestamp, format: .dateTime.month().day()) }
            }.font(PulseTheme.font(size: 9)).foregroundStyle(PulseTheme.secondary)
        }.accessibilityLabel(L10n.text("夜间 HRV 历史趋势"))
    }
}

struct HRVDetailView: View {
    @ObservedObject var model: AppModel
    let kind: MetricKind
    @State private var selectedDay: Date?
    @State private var range = 28
    @State private var cursor: Date?
    @State private var trendHoveredDay: Date?

    private var report: GarminHRVReport? { model.hrvReport }
    private var day: Date { selectedDay ?? report?.latest?.day ?? Calendar.current.startOfDay(for: Date()) }
    private var summary: GarminHRVSummary? { report?.summaries.first { Calendar.current.isDate($0.day, inSameDayAs: day) } }
    private var nights: [MetricSeriesPoint] { report?.nights[GarminHealthMetrics.calendarDate(day)] ?? [] }
    private var days: [GarminHRVSummary] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -(range - 1), to: Calendar.current.startOfDay(for: Date()))!
        return (report?.summaries ?? []).filter { $0.day >= cutoff }
    }
    private var nearest: MetricSeriesPoint? {
        guard let cursor else { return nil }
        guard let point = nights.min(by: { abs($0.timestamp.timeIntervalSince(cursor)) < abs($1.timestamp.timeIntervalSince(cursor)) }),
              abs(point.timestamp.timeIntervalSince(cursor)) <= 300 else { return nil }
        return point
    }
    private var hoveredTrendSummary: GarminHRVSummary? {
        guard let target = trendHoveredDay else { return nil }
        return days.min(by: { abs($0.day.timeIntervalSince(target)) < abs($1.day.timeIntervalSince(target)) })
    }
    private var nightDomain: ClosedRange<Double> {
        let vals = nights.compactMap(\.value) + [summary?.baselineLow, summary?.baselineHigh].compactMap { $0 }
        let low = max(0, (vals.min() ?? 20) - 8)
        let high = max(low + 10, (vals.max() ?? 80) + 8)
        return low...high
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PulseLayout.sectionGap) {
            HStack {
                PulseBackButton(title: "返回健康看板") { model.goBack() }
                Spacer()
                Button(L10n.text("刷新记录")) { Task { await model.refreshHealthMetrics(force: true); await model.loadHRVNight(day) } }
                    .disabled(model.preview || model.isRefreshingHealth || model.hrvLoading)
                    .buttonStyle(PulseButtonStyle())
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    Text(L10n.text("夜间 HRV 与恢复趋势")).font(PulseTheme.font(size: 24, weight: .semibold))
                    Spacer(minLength: 8)
                    dateControls
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.text("夜间 HRV 与恢复趋势")).font(PulseTheme.font(size: 24, weight: .semibold))
                    dateControls
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12, alignment: .top)], spacing: 12) {
                valueCard("夜间 HRV", value: summary?.night, unit: "毫秒", accent: PulseTheme.mint)
                valueCard("HRV 七天平均", value: summary?.weekly, unit: "毫秒", accent: .orange)
                valueCard("HRV 最高五分钟", value: summary?.high, unit: "毫秒", accent: PulseTheme.mint)
                statusCard
            }
            overnightCard
            multiDayCard
        }
        .task(id: day) {
            model.detailDay = day
            if report?.nights[GarminHealthMetrics.calendarDate(day)] == nil { await model.loadHRVNight(day) }
        }
    }

    private var dateControls: some View {
        HStack(spacing: 8) {
            PulseDateStepper(
                date: Binding(get: { day }, set: { selectedDay = $0; cursor = nil }),
                onStep: { amount in
                    if let next = Calendar.current.date(byAdding: .day, value: amount, to: day) {
                        selectedDay = min(next, Date()); cursor = nil
                    }
                }
            )
            if let latestDay = report?.latest?.day, !Calendar.current.isDate(day, inSameDayAs: latestDay) {
                Button(L10n.text("最近可用记录")) { selectedDay = latestDay; cursor = nil }
                    .buttonStyle(PulseButtonStyle())
                    .foregroundStyle(PulseTheme.mint)
            }
        }
    }

    private var statusCard: some View {
        PulseCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.text("HRV 状态")).font(PulseTheme.font(size: 11.5)).foregroundStyle(PulseTheme.secondary)
                Text(summary?.status?.title ?? "—")
                    .font(PulseTheme.font(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(statusColor(summary?.status))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if let lower = summary?.baselineLow, let upper = summary?.baselineHigh {
                    Text(L10n.format("个人基线：{0}–{1} 毫秒", number(lower), number(upper)))
                        .font(PulseTheme.font(size: 10.5)).foregroundStyle(PulseTheme.secondary).monospacedDigit()
                } else {
                    Text(L10n.text("暂无个人基线")).font(PulseTheme.font(size: 10.5)).foregroundStyle(PulseTheme.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var overnightCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.text("夜间采样")).font(PulseTheme.font(size: 15, weight: .semibold))
                    Text(day, format: .dateTime.month().day())
                        .font(PulseTheme.font(size: 11.5)).foregroundStyle(PulseTheme.secondary)
                    Spacer()
                    if let point = nearest, let value = point.value {
                        HStack(spacing: 6) {
                            Text(point.timestamp, format: .dateTime.hour().minute()).monospacedDigit().foregroundStyle(PulseTheme.secondary)
                            Text("\(number(value)) \(L10n.text("毫秒"))")
                                .font(PulseTheme.font(size: 14, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundStyle(PulseTheme.mint)
                        }
                    } else if !nights.isEmpty {
                        Text(L10n.text("移动指针查看读数。")).font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                    }
                }
                if !nights.contains(where: { $0.value != nil }) {
                    VStack(spacing: 8) {
                        if model.hrvLoading { ProgressView().controlSize(.small) }
                        else { Image(systemName: "waveform.path.ecg").font(.title3).foregroundStyle(PulseTheme.secondary) }
                        Text(L10n.text(model.hrvLoading ? "正在读取夜间 HRV…" : "该夜间尚无 HRV 记录"))
                            .font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else {
                    Chart {
                        if let low = summary?.baselineLow, let high = summary?.baselineHigh,
                           let first = nights.first?.timestamp, let last = nights.last?.timestamp {
                            RectangleMark(
                                xStart: .value("Start", first),
                                xEnd: .value("End", last),
                                yStart: .value("Low", low),
                                yEnd: .value("High", high)
                            )
                            .foregroundStyle(PulseTheme.mint.opacity(0.09))
                        }
                        ForEach(Array(nightSegments.enumerated()), id: \.offset) { index, segment in
                            ForEach(segment) { point in
                                if let value = point.value {
                                    AreaMark(
                                        x: .value("Time", point.timestamp),
                                        yStart: .value("Min", nightDomain.lowerBound),
                                        yEnd: .value("HRV", value),
                                        series: .value("Segment", index)
                                    )
                                    .foregroundStyle(LinearGradient(colors: [PulseTheme.mint.opacity(0.22), PulseTheme.mint.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                                    LineMark(x: .value("Time", point.timestamp), y: .value("HRV", value), series: .value("Segment", index))
                                        .foregroundStyle(PulseTheme.mint)
                                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                                }
                            }
                        }
                        if let point = nearest, let value = point.value {
                            RuleMark(x: .value("Time", point.timestamp))
                                .foregroundStyle(Color.primary.opacity(0.4))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            PointMark(x: .value("Time", point.timestamp), y: .value("HRV", value))
                                .foregroundStyle(PulseTheme.mint)
                                .symbolSize(45)
                        }
                    }
                    .chartYScale(domain: nightDomain)
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                            AxisValueLabel().foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    .chartXAxis {
                        AxisMarks { _ in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.06))
                            AxisValueLabel().foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    .frame(height: 200)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle().fill(.clear).contentShape(Rectangle()).onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    let frame = geometry[proxy.plotAreaFrame]
                                    cursor = frame.contains(location) ? proxy.value(atX: location.x - frame.minX, as: Date.self) : nil
                                case .ended: cursor = nil
                                }
                            }
                        }
                    }
                }
                if !model.hrvMessage(for: day).isEmpty {
                    PulseNotice(text: model.hrvMessage(for: day), symbol: "exclamationmark.triangle", warning: true)
                }
            }
        }
    }

    private var multiDayCard: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("夜间均值与七天平均")).font(PulseTheme.font(size: 15, weight: .semibold))
                        if let hovered = hoveredTrendSummary {
                            Text("\(hovered.day.formatted(.dateTime.month().day().locale(L10n.locale))) · \(L10n.text("夜间 HRV")) \(number(hovered.night)) · \(L10n.text("HRV 七天平均")) \(number(hovered.weekly)) \(L10n.text("毫秒"))")
                                .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.mint).monospacedDigit()
                        } else {
                            Text(L10n.text("绿色：夜间均值；橙色：佳明七天平均；淡色范围：个人基线。点击柱形或下方日期切换当晚。"))
                                .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    PulseSegmentBar(
                        options: [(7, L10n.text("7 天")), (28, L10n.text("28 天"))],
                        selection: $range
                    )
                }
                if days.isEmpty {
                    Text(L10n.text("暂无多日 HRV 记录")).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 140)
                } else {
                    Chart(days) { item in
                        if let low = item.baselineLow, let high = item.baselineHigh {
                            RectangleMark(
                                xStart: .value("Day", item.day.addingTimeInterval(-36000)),
                                xEnd: .value("Day", item.day.addingTimeInterval(36000)),
                                yStart: .value("Low", low),
                                yEnd: .value("High", high)
                            )
                            .foregroundStyle(PulseTheme.mint.opacity(0.11))
                        }
                        if let value = item.night {
                            let isSelected = Calendar.current.isDate(item.day, inSameDayAs: day)
                            BarMark(x: .value("Day", item.day, unit: .day), y: .value("HRV", value))
                                .foregroundStyle(isSelected ? PulseTheme.mint : PulseTheme.mint.opacity(0.55))
                                .cornerRadius(3)
                        }
                        if let value = item.weekly {
                            LineMark(x: .value("Day", item.day), y: .value("Weekly", value))
                                .foregroundStyle(Color.orange)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                            PointMark(x: .value("Day", item.day), y: .value("Weekly", value))
                                .foregroundStyle(Color.orange)
                                .symbolSize(24)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.07))
                            AxisValueLabel().foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    .chartXAxis {
                        AxisMarks { _ in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.05))
                            AxisValueLabel().foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    .frame(height: 185)
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let loc):
                                        let frame = geometry[proxy.plotAreaFrame]
                                        trendHoveredDay = frame.contains(loc) ? proxy.value(atX: loc.x - frame.minX, as: Date.self) : nil
                                    case .ended: trendHoveredDay = nil
                                    }
                                }
                                .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                                    let frame = geometry[proxy.plotAreaFrame]
                                    guard frame.contains(value.location),
                                          let picked: Date = proxy.value(atX: value.location.x - frame.minX, as: Date.self),
                                          let match = days.min(by: { abs($0.day.timeIntervalSince(picked)) < abs($1.day.timeIntervalSince(picked)) }) else { return }
                                    selectedDay = match.day
                                    cursor = nil
                                })
                        }
                    }
                    PulseDisclosure(L10n.format("每日记录明细（{0} 天）", String(days.count)), embedded: true) {
                        VStack(spacing: 0) {
                            ForEach(days.reversed()) { item in
                                let isSelected = Calendar.current.isDate(item.day, inSameDayAs: day)
                                Button { selectedDay = item.day; cursor = nil } label: {
                                    HStack {
                                        Text(item.day, format: .dateTime.month().day().weekday(.abbreviated))
                                            .font(PulseTheme.font(size: 12, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(isSelected ? PulseTheme.mint : Color.primary)
                                        Spacer()
                                        Text(number(item.night) + " / " + number(item.weekly) + " " + L10n.text("毫秒"))
                                            .font(PulseTheme.font(size: 12)).monospacedDigit()
                                        Text(item.status?.title ?? "—")
                                            .font(PulseTheme.font(size: 11.5))
                                            .foregroundStyle(statusColor(item.status))
                                            .frame(minWidth: 72, alignment: .trailing)
                                    }
                                    .padding(.vertical, 6).padding(.horizontal, 6).contentShape(Rectangle())
                                }
                                .buttonStyle(PulseRowButtonStyle())
                                if item.id != days.first?.id { Divider().opacity(0.45) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func statusColor(_ status: GarminHRVStatus?) -> Color {
        switch status {
        case .balanced: return PulseTheme.mint
        case .low, .poor, .unbalanced, .unbalancedLow, .unbalancedUpper: return PulseTheme.warning
        default: return PulseTheme.secondary
        }
    }
    private var nightSegments: [[MetricSeriesPoint]] {
        var result: [[MetricSeriesPoint]] = [], current: [MetricSeriesPoint] = []
        for point in nights {
            if point.value == nil || current.last.map({ point.timestamp.timeIntervalSince($0.timestamp) > 900 }) == true {
                if !current.isEmpty { result.append(current); current = [] }
            }
            if point.value != nil { current.append(point) }
        }
        if !current.isEmpty { result.append(current) }; return result
    }
    private func number(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—" }
    private func valueCard(_ title: String, value: Double?, unit: String, accent: Color) -> some View {
        PulseCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.text(title)).font(PulseTheme.font(size: 11.5)).foregroundStyle(PulseTheme.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(number(value)).font(PulseTheme.font(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(L10n.text(unit)).font(PulseTheme.font(size: 10.5)).foregroundStyle(PulseTheme.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
