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
        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
            SectionHeaderBar(title: "Zone Traffic Analytics (24h)") {
                // Live cache rate, as the standard status capsule badge.
                if !isLoading, !hasNoData, viewModel.averageCacheHitRate24h > 0 {
                    CapsuleBadge(
                        text: Text(
                            "\(viewModel.averageCacheHitRate24h.formatted(.percent.precision(.fractionLength(1)))) Cache"
                        ),
                        tone: .success,
                        systemImage: StatusTone.success.symbol
                    )
                }
            }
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
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.tint)
            }
        } else if hasNoData {
            DashboardStatusRow(title: Text("No Traffic Data"), systemImage: AppSymbol.traffic)
        } else {
            chartCard
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                // Big metric value, with the scrubbed point's time as a capsule while scrubbing.
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(currentDisplayValue)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    if selectedPoint == nil {
                        Text("Total (24h)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if let selected = selectedPoint {
                        CapsuleBadge(verbatim: selected.timeString, tone: .neutral)
                    }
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
                .frame(height: 160)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Zone Traffic Analytics (24h)"))
                .accessibilityValue(Text(verbatim: currentDisplayValue))
        }
        .padding(LayoutSpacing.cardPadding)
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
                            themeColor.opacity(0.32),
                            themeColor.opacity(0.06),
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
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(themeColor)
            }

            // Scrubbing Rule Mark
            if let selected = selectedPoint {
                let selectedVal = valueForMetric(selected, metric: viewModel.selectedChartMetric)

                RuleMark(x: .value("Selected", selected.date))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundStyle(themeColor.opacity(0.6))

                PointMark(
                    x: .value("Selected", selected.date),
                    y: .value("SelectedValue", selectedVal)
                )
                .symbolSize(45)
                .foregroundStyle(themeColor)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: viewModel.selectedChartMetric)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .foregroundStyle(Color(.separator).opacity(0.3))
                AxisValueLabel(
                    format: DateFormatters.chartXAxisHourly,
                    collisionResolution: .greedy
                )
                .font(.caption2.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color(.separator).opacity(0.2))
                AxisValueLabel {
                    if let dVal = value.as(Double.self) {
                        Text(axisLabel(dVal))
                            .font(.caption2.weight(.medium).monospacedDigit())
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
