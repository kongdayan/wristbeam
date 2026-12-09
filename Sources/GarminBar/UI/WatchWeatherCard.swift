import SwiftUI

struct WatchWeatherCard: View {
    @ObservedObject var weather: WatchWeatherController
    let preview: Bool

    var body: some View {
        PulseCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(L10n.text("手表天气"), systemImage: "cloud.sun.fill")
                            .font(PulseTheme.font(size: 15, weight: .semibold))
                        if !weather.enabled {
                            Text(L10n.text("天气同步已关闭"))
                                .font(PulseTheme.font(size: 12))
                                .foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    Toggle(L10n.text("同步天气"), isOn: $weather.enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .disabled(preview)
                        .accessibilityLabel(L10n.text("同步天气"))
                }
                if weather.enabled {
                    Divider().overlay(PulseTheme.separator)
                    HStack(alignment: .center, spacing: 12) {
                        Text(L10n.text("天气来源"))
                            .font(PulseTheme.font(size: 13, weight: .medium))
                        PulseSegmentBar(
                            options: [
                                (WatchWeatherSource.openMeteo, "Open-Meteo"),
                                (WatchWeatherSource.garmin, L10n.text("设备云账号"))
                            ],
                            selection: $weather.source
                        ).disabled(preview)
                        Spacer(minLength: 8)
                        if weather.source == .openMeteo {
                            Link("Open-Meteo ↗", destination: URL(string: "https://open-meteo.com/")!)
                                .buttonStyle(.plain)
                                .font(PulseTheme.font(size: 11))
                                .foregroundStyle(PulseTheme.secondary)
                        }
                    }
                    HStack(spacing: 8) {
                        TextField(L10n.text("输入城市名称"), text: $weather.cityQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { weather.searchCity() }
                            .accessibilityLabel(L10n.text("输入城市名称"))
                        Button(L10n.text("查找城市")) { weather.searchCity() }
                            .buttonStyle(PulseButtonStyle(compact: true))
                            .disabled(weather.locationBusy || preview)
                        Button { weather.locate() } label: {
                            Image(systemName: "location.fill")
                        }
                        .buttonStyle(PulseButtonStyle(compact: true))
                        .disabled(weather.locationBusy || preview)
                        .help(L10n.text("获取当前位置"))
                        .accessibilityLabel(L10n.text("获取当前位置"))
                    }
                    if weather.locationBusy { ProgressView().controlSize(.small) }
                    if !weather.locationStatus.isEmpty {
                        Text(L10n.text(weather.locationStatus))
                            .font(PulseTheme.font(size: 11))
                            .foregroundStyle(PulseTheme.secondary)
                    }
                    ForEach(Array(weather.candidates.enumerated()), id: \.offset) { _, candidate in
                        Button { weather.select(candidate) } label: {
                            HStack {
                                Image(systemName: "mappin.and.ellipse").foregroundStyle(PulseTheme.mint)
                                Text(candidate.name)
                                Spacer()
                                Image(systemName: "checkmark.circle").foregroundStyle(PulseTheme.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .contentShape(Rectangle())
                        }.buttonStyle(PulseRowButtonStyle())
                    }
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            if let location = weather.location {
                                HStack(spacing: 6) {
                                    Image(systemName: "mappin.circle.fill").foregroundStyle(PulseTheme.mint)
                                    Text(location.name).font(PulseTheme.font(size: 12, weight: .medium))
                                    Text("·").foregroundStyle(PulseTheme.secondary)
                                    Text(L10n.text(weather.status)).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                                }
                            } else {
                                Text(L10n.text(weather.status)).font(PulseTheme.font(size: 12)).foregroundStyle(PulseTheme.secondary)
                            }
                            if let date = weather.lastDelivered {
                                HStack(spacing: 4) { Text(L10n.text("最近发送")); Text(date, style: .time) }
                                    .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if weather.refreshing { ProgressView().controlSize(.small) }
                        Button(L10n.text("更新并发送")) { weather.refresh() }
                            .buttonStyle(PulseButtonStyle(compact: true))
                            .disabled(!weather.available || weather.refreshing || preview)
                    }
                    if weather.missingSections.contains(where: { $0 != "alerts" || weather.source == .garmin }) {
                        Text(L10n.text("部分预报或预警暂未获取，将在下次更新时重试。"))
                            .font(PulseTheme.font(size: 11)).foregroundStyle(PulseTheme.secondary)
                    }
                }
            }
        }
    }
}
