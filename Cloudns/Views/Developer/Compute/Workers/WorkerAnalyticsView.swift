import Charts
import SwiftUI

// MARK: - WorkerAnalyticsView

// Apple HIG Compliant Cloudflare Worker Invocations, Latency & Error Rate Analytics

public struct WorkerAnalyticsView: View {
    @Environment(\.themeAccent) private var themeAccent
    public let accountId: String
    public let scriptName: String

    @StateObject private var viewModel: WorkerAnalyticsViewModel

    // Interactive Scrubbing States
    @State private var selectedPoint: AggregatedWorkerDataPoint?
    @State private var selectedCpuPoint: AggregatedWorkerDataPoint?

    public init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerAnalyticsViewModel(accountId: accountId, scriptName: scriptName))
    }

    private var isHourlyData: Bool {
        if let first = viewModel.dataPoints.first {
            return first.timestamp.contains("T") || first.timestamp.contains(":")
        }
        return viewModel.loadedDays == 1
    }

    private var chartXRange: ClosedRange<Date> {
        if let first = viewModel.dataPoints.first?.date,
           let last = viewModel.dataPoints.last?.date {
            if first < last {
                return first ... last
            } else if first == last {
                return first.addingTimeInterval(-1800) ... last.addingTimeInterval(1800)
            }
        }
        let now = Date()
        return now ... now.addingTimeInterval(3600)
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 1. Unified Header & Time Range Picker Bar
            headerBar
                .padding(.horizontal, LayoutSpacing.page)
                .padding(.top, 12)
                .padding(.bottom, 12)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Worker Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty {
                ScrollView {
                    if let errorMessage = viewModel.errorMessage {
                        NativeErrorStateView(title: "Worker Analytics", message: errorMessage) {
                            Task { await viewModel.fetchAnalytics(isRefresh: true) }
                        }
                        .frame(minHeight: 450)
                    } else {
                        NativeEmptyStateView(
                            title: "No Invocations Data",
                            systemImage: AppSymbol.traffic,
                            description: "No Worker invocations recorded for \(scriptName) in the selected time range."
                        )
                        .frame(minHeight: 450)
                    }
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        // A failed refresh keeps the charts but must not fail silently.
                        if let errorMessage = viewModel.errorMessage {
                            ErrorBanner(message: errorMessage)
                        }

                        // 2. 4 Key Metrics Cards Grid
                        metricsGrid

                        // 3. Invocations & Errors Line & Area Chart with Scrubbing
                        invocationsLineChartCard

                        // 4. CPU Execution Latency Line Chart P50 & P99 with Scrubbing
                        cpuLatencyLineChartCard

                        // 5. Performance Insights Card
                        insightsCard
                    }
                    .padding(.horizontal, LayoutSpacing.page)
                    .padding(.bottom, 24)
                    .opacity(viewModel.isLoading ? 0.6 : 1.0)
                    .animation(.easeInOut(duration: 0.2), value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Worker Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchAnalytics()
            }
        }
    }

    // MARK: - 1. Header Bar

    private var headerBar: some View {
        VStack(spacing: 12) {
            ResourceHeaderCard(
                systemImage: AppSymbol.workers,
                title: scriptName,
                subtitle: String(localized: "Worker Analytics")
            )

            Picker("Range", selection: $viewModel.selectedDays) {
                Text("24h").tag(1)
                Text("7d").tag(7)
                Text("30d").tag(30)
            }
            .pickerStyle(.segmented)
            .onChange(of: viewModel.selectedDays) { _ in
                HapticManager.impact(.light)
                selectedPoint = nil
                selectedCpuPoint = nil
                Task {
                    await viewModel.fetchAnalytics()
                }
            }
        }
    }

    // MARK: - 2. 4 Metrics Cards Grid

    private var metricsGrid: some View {
        StatTileGrid(items: [
            StatTileItem(
                id: "invocations",
                title: Text("Invocations"),
                value: MetricFormatters.compactNumber(viewModel.totalRequests),
                systemImage: AppSymbol.hyperdrive,
                caption: Text("\(MetricFormatters.compactNumber(viewModel.totalSubrequests)) Subrequests")
            ),
            StatTileItem(
                id: "error-rate",
                title: Text("Error Rate"),
                // No invocations in range: the rate is unknown, never a made-up 0%.
                value: viewModel.totalRequests > 0
                    ? (viewModel.errorRatePercentage / 100.0).formatted(.percent.precision(.fractionLength(1)))
                    : nil,
                systemImage: AppSymbol.warning,
                caption: Text("\(MetricFormatters.compactNumber(viewModel.totalErrors)) Errors"),
                tone: viewModel.totalErrors > 0 ? .error : nil
            ),
            StatTileItem(
                id: "median-cpu",
                title: Text("Median CPU"),
                value: "\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms",
                systemImage: AppSymbol.timer,
                caption: Text("50th Percentile")
            ),
            StatTileItem(
                id: "max-cpu",
                title: Text("Max CPU (P99)"),
                value: "\(viewModel.maxCpuP99.formatted(.number.precision(.fractionLength(2)))) ms",
                systemImage: AppSymbol.requests,
                caption: Text("99th Percentile")
            )
        ])
    }

    // MARK: - 5. Insights & Summary

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: AppSymbol.sparkles)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themeAccent)
                    .accessibilityHidden(true)
                Text("Worker Performance Summary")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            HStack {
                Text("Subrequest Ratio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                let ratio = viewModel.totalRequests > 0 ? Double(viewModel.totalSubrequests) / Double(viewModel.totalRequests) : 0
                Text("\(ratio.formatted(.number.precision(.fractionLength(1)))) subrequests / req")
                    .font(.caption.weight(.semibold).monospacedDigit())
            }

            Divider()

            HStack {
                Text("Execution Health")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                (viewModel.totalErrors == 0
                    ? Text("Fully Operational")
                    : Text("\(viewModel.totalErrors) Exceptions Detected"))
                    .capsuleBadge(viewModel.totalErrors == 0 ? .success : .warning)
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }

    // MARK: - Helpers

    private func formattedPointDate(_ point: AggregatedWorkerDataPoint) -> String {
        DateFormatters.formatChartDetailDate(point.date, isHourly: isHourlyData)
    }

    private func findClosestWorkerPoint(for date: Date, in points: [AggregatedWorkerDataPoint]) -> AggregatedWorkerDataPoint? {
        guard !points.isEmpty else { return nil }
        return points.min(by: {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        })
    }
}

// MARK: - Charts

extension WorkerAnalyticsView {
    private var invocationsLineChartCard: some View {
        let maxReq = viewModel.dataPoints.map { $0.requests }.max() ?? 10
        let yUpper = max(10.0, Double(maxReq) * 1.18)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: AppSymbol.traffic)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeAccent)
                            .accessibilityHidden(true)
                        Text("Invocations Traffic")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }

                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(verbatim: MetricFormatters.compactNumber(selectedPoint?.requests ?? viewModel.totalRequests))
                            .font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(selectedPoint != nil ? LocalizedStringKey("requests") : LocalizedStringKey("total"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        if let selected = selectedPoint, selected.errors > 0 {
                            Text("(\(selected.errors) errors)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(StatusTone.error.textColor)
                        }
                    }
                }

                Spacer()

                if let selected = selectedPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .capsuleBadge(.accent)
                } else {
                    Text("Drag to Inspect")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 48)

            Chart {
                ForEach(viewModel.dataPoints) { pt in
                    AreaMark(
                        x: .value("Time", pt.date),
                        y: .value("Requests", pt.requests)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [themeAccent.opacity(0.32), themeAccent.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Time", pt.date),
                        y: .value("Requests", pt.requests)
                    )
                    .foregroundStyle(themeAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)

                    if pt.errors > 0 {
                        BarMark(
                            x: .value("Time", pt.date),
                            y: .value("Errors", pt.errors),
                            width: .fixed(6)
                        )
                        .foregroundStyle(StatusTone.error.color.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }

                if let selected = selectedPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("Requests", selected.requests)
                    )
                    .symbol {
                        ZStack {
                            Circle()
                                .fill(themeAccent.opacity(0.25))
                                .frame(width: 16, height: 16)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 8, height: 8)
                                .shadow(color: themeAccent, radius: 4)
                            Circle()
                                .stroke(themeAccent, lineWidth: 2)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
            }
            .id("worker_invocations_\(viewModel.loadedDays)")
            .frame(height: 220)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    if let count = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: MetricFormatters.compactNumber(count))
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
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
                                .onChanged { value in
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        if let closest = findClosestWorkerPoint(for: date, in: viewModel.dataPoints) {
                                            if selectedPoint?.id != closest.id {
                                                HapticManager.impact(.light)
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
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }

    private var cpuLatencyLineChartCard: some View {
        let maxCpu = viewModel.dataPoints.map { max($0.cpuP50, $0.cpuP99) }.max() ?? 10.0
        let yUpper = max(2.0, maxCpu * 1.18)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: AppSymbol.workers)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(themeAccent)
                            .accessibilityHidden(true)
                        Text("CPU Execution Time")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }

                    if let selected = selectedCpuPoint {
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            Text("\(selected.cpuP50.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(themeAccent)
                            Text("P50")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)

                            Text("•")
                                .foregroundStyle(.secondary)

                            Text("\(selected.cpuP99.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(StatusTone.warning.textColor)
                            Text("P99")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            Text("\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(themeAccent)
                            Text("avg P50")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)

                            Text("•")
                                .foregroundStyle(.secondary)

                            Text("\(viewModel.maxCpuP99.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(StatusTone.warning.textColor)
                            Text("max P99")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                if let selected = selectedCpuPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .capsuleBadge(.accent)
                } else {
                    HStack(spacing: 8) {
                        Label("P50", systemImage: AppSymbol.legendDot)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(themeAccent)
                        Label("P99", systemImage: AppSymbol.legendDot)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(StatusTone.warning.textColor)
                    }
                }
            }
            .frame(minHeight: 48)

            Chart {
                ForEach(viewModel.dataPoints) { pt in
                    LineMark(
                        x: .value("Time", pt.date),
                        y: .value("CPU P50", pt.cpuP50)
                    )
                    .foregroundStyle(themeAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Time", pt.date),
                        y: .value("CPU P99", pt.cpuP99)
                    )
                    .foregroundStyle(StatusTone.warning.textColor)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [4, 3]))
                    .interpolationMethod(.monotone)
                }

                if let selected = selectedCpuPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("CPU P50", selected.cpuP50)
                    )
                    .symbol {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(themeAccent, lineWidth: 2))
                            .shadow(color: themeAccent, radius: 4)
                    }
                }
            }
            .id("worker_cpu_\(viewModel.loadedDays)")
            .frame(height: 200)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    if let count = value.as(Double.self) {
                        AxisValueLabel {
                            Text("\(count.formatted(.number.precision(.fractionLength(1)))) ms")
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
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
                                .onChanged { value in
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        if let closest = findClosestWorkerPoint(for: date, in: viewModel.dataPoints) {
                                            if selectedCpuPoint?.id != closest.id {
                                                HapticManager.impact(.light)
                                                selectedCpuPoint = closest
                                            }
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    selectedCpuPoint = nil
                                }
                        )
                }
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }
}
