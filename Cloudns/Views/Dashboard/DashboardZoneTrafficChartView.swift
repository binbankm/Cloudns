import Charts
import SwiftUI

// MARK: - DashboardZoneTrafficChartView

/// 24 h fleet traffic across the account's active domains, under the same section header as the
/// rest of the dashboard (cache-rate capsule in the header's trailing slot). With no data (or
/// while loading, or after a failure with nothing cached) it collapses to the shared one-row
/// status card so it never takes half the screen; with data it expands to the interactive chart.

struct DashboardZoneTrafficChartView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @State private var selectedPoint: FleetHourlyMetric?
    @Environment(\.themeAccent) private var accent

    /// Nothing to draw: the request finished without points, or every point is zero.
    private var hasNoData: Bool {
        viewModel.fleetAnalyticsSettled && !viewModel.isFetchingFleetAnalytics
            && (viewModel.fleetMetrics.isEmpty || viewModel.fleetMetricsAllZero)
    }

    private var isLoading: Bool {
        viewModel.fleetMetrics.isEmpty && !viewModel.fleetAnalyticsSettled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.headerToContent) {
            // Cache-rate capsule lives inside the card: in the header it truncated
            // the section title on narrow screens.
            SectionHeaderBar("Traffic")
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            DashboardStatusRow(title: Text("Loading Analytics…"), systemImage: AppSymbol.traffic) {
                ProgressView()
            }
        } else if hasNoData, viewModel.fleetAnalyticsFailed {
            DashboardStatusRow(
                title: Text("Couldn't load this section. Pull to refresh."),
                systemImage: AppSymbol.traffic,
                tone: .warning
            ) {
                Button("Try Again") {
                    HapticManager.selection()
                    viewModel.fetchFleetAnalytics()
                }
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                .foregroundStyle(.tint)
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
            }
        } else if hasNoData {
            DashboardStatusRow(title: Text("No Traffic Data"), systemImage: AppSymbol.traffic)
        } else {
            chartCard
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                // Big metric value, with the scrubbed point's time as a capsule while scrubbing.
                HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.md) {
                    Text(currentDisplayValue)
                        .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)

                    if selectedPoint == nil {
                        Text("Total (24h)")
                            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if let selected = selectedPoint {
                        CapsuleBadge(verbatim: selected.timeString, tone: .neutral)
                    } else if viewModel.averageCacheHitRate24h > 0 {
                        CapsuleBadge(
                            text: Text(
                                "\(viewModel.averageCacheHitRate24h.formatted(.percent.precision(.fractionLength(1)))) Cache"
                            ),
                            tone: .success,
                            systemImage: StatusTone.success.symbol
                        )
                    }
                }

                if viewModel.fleetAnalyticsFailed {
                    // The chart below is the last successful snapshot, not live data.
                    Text("Couldn't load this section. Pull to refresh.")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(StatusTone.warning.textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Picker("Metric", selection: $viewModel.selectedChartMetric) {
                    ForEach(DashboardChartMetric.allCases) { metric in
                        Text(LocalizedStringKey(metric.title)).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: viewModel.selectedChartMetric) { _ in
                    selectedPoint = nil
                }
            }

            chartBodyView
                .frame(height: DesignTokens.Layout.chartHeightCompact)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Zone Traffic Analytics (24h)"))
                .accessibilityValue(Text(verbatim: currentDisplayValue))
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    @ViewBuilder
    private var chartBodyView: some View {
        let metrics = viewModel.fleetMetrics
        let themeColor = metricColor(viewModel.selectedChartMetric)

        Chart {
            ForEach(metrics) { item in
                let value = valueForMetric(item, metric: viewModel.selectedChartMetric)

                // Area Glow
                AreaMark(
                    x: .value("Time", item.date),
                    y: .value("Value", value)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            themeColor.opacity(DesignTokens.Opacity.medium),
                            themeColor.opacity(DesignTokens.Opacity.hairlineLight),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Main Line
                LineMark(
                    x: .value("Time", item.date),
                    y: .value("Value", value)
                )
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                .foregroundStyle(themeColor)
            }

            // Scrubbing Rule Mark
            if let selected = selectedPoint {
                let selectedVal = valueForMetric(selected, metric: viewModel.selectedChartMetric)

                RuleMark(x: .value("Selected", selected.date))
                    .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [4, 4]))
                    .foregroundStyle(themeColor.opacity(DesignTokens.Opacity.secondary))

                PointMark(
                    x: .value("Selected", selected.date),
                    y: .value("SelectedValue", selectedVal)
                )
                .symbolSize(45)
                .foregroundStyle(themeColor)
            }
        }
        .animation(DesignTokens.Motion.standard, value: viewModel.selectedChartMetric)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [2, 2]))
                    .foregroundStyle(Color(.separator).opacity(DesignTokens.Opacity.medium))
                AxisValueLabel(
                    format: DateFormatters.chartXAxisHourly,
                    collisionResolution: .greedy
                )
                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline))
                    .foregroundStyle(Color(.separator).opacity(DesignTokens.Opacity.muted))
                AxisValueLabel {
                    if let dVal = value.as(Double.self) {
                        Text(axisLabel(dVal))
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                let frame = geo[proxy.plotAreaFrame]
                                let locationX = drag.location.x - frame.origin.x
                                guard locationX >= 0, locationX <= frame.width else { return }

                                if let date = proxy.value(atX: locationX, as: Date.self) {
                                    // Find closest point by date
                                    let closest = metrics.min {
                                        abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                                    }
                                    if let closest {
                                        if closest != selectedPoint {
                                            HapticManager.selection()
                                            selectedPoint = closest
                                        }
                                    }
                                }
                            }
                            .onEnded { _ in
                                selectedPoint = nil
                            }
                    )
            }
        }
    }

    // MARK: - Helpers

    /// Y-axis labels in the metric's own unit (bandwidth as bytes, not a bare compact number).
    private func axisLabel(_ value: Double) -> String {
        switch viewModel.selectedChartMetric {
        case .requests, .threats:
            return MetricFormatters.compactNumber(value)
        case .bandwidth:
            return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .binary)
        }
    }

    private func valueForMetric(_ item: FleetHourlyMetric, metric: DashboardChartMetric) -> Double {
        switch metric {
        case .requests:
            return item.requests
        case .bandwidth:
            return item.bytes
        case .threats:
            return item.threats
        }
    }

    /// Requests and bandwidth follow the theme colour; threats keep the fixed error tone.
    private func metricColor(_ metric: DashboardChartMetric) -> Color {
        switch metric {
        case .requests, .bandwidth: return accent
        case .threats: return StatusTone.error.fillColor
        }
    }

    private var currentDisplayValue: String {
        if let selected = selectedPoint {
            switch viewModel.selectedChartMetric {
            case .requests:
                return MetricFormatters.compactNumber(selected.requests)
            case .bandwidth:
                return ByteCountFormatter.string(fromByteCount: Int64(selected.bytes), countStyle: .binary)
            case .threats:
                return Int(selected.threats).formatted()
            }
        }

        switch viewModel.selectedChartMetric {
        case .requests:
            return MetricFormatters.compactNumber(viewModel.totalFleetRequests24h)
        case .bandwidth:
            return ByteCountFormatter.string(fromByteCount: Int64(viewModel.totalFleetBandwidth24h), countStyle: .binary)
        case .threats:
            return Int(viewModel.totalThreats24h).formatted()
        }
    }
}
