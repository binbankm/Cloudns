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
                // Pad by half a bucket on each side: with the domain ending
                // exactly on the first/last point, the clipped plot cuts
                // those points (and the line caps) in half at the edges.
                let buckets = max(viewModel.dataPoints.count - 1, 1)
                let halfBucket = last.timeIntervalSince(first) / Double(buckets) / 2
                return first.addingTimeInterval(-halfBucket) ... last.addingTimeInterval(halfBucket)
            } else if first == last {
                return first.addingTimeInterval(-1800) ... last.addingTimeInterval(1800)
            }
        }
        let now = Date()
        return now ... now.addingTimeInterval(3600)
    }

    /// Contiguous runs of buckets that actually have a CPU sample. Buckets
    /// with no invocations carry cpu == 0 ("no sample", not 0 ms); plotting
    /// them dragged the line to zero between peaks — the dense sawtooth.
    /// Each run is drawn as its own series so the line breaks over idle
    /// buckets instead of dipping or bridging.
    private func cpuSegments(_ value: KeyPath<AggregatedWorkerDataPoint, Double>) -> [[AggregatedWorkerDataPoint]] {
        var segments: [[AggregatedWorkerDataPoint]] = []
        var current: [AggregatedWorkerDataPoint] = []
        for point in viewModel.dataPoints {
            if point.requests > 0, point[keyPath: value] > 0 {
                current.append(point)
            } else if !current.isEmpty {
                segments.append(current)
                current = []
            }
        }
        if !current.isEmpty { segments.append(current) }
        return segments
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // 1. Unified Header & Time Range Picker Bar
            headerBar
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.top, DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.lg)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Worker Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty {
                ScrollView {
                    if let errorMessage = viewModel.errorMessage {
                        NativeErrorStateView(title: "Worker Analytics", message: errorMessage) {
                            Task { await viewModel.fetchAnalytics(isRefresh: true) }
                        }
                        .frame(minHeight: DesignTokens.Layout.analyticsStateMinHeight)
                    } else {
                        NativeEmptyStateView(
                            title: "No Invocations Data",
                            systemImage: AppSymbol.traffic,
                            description: "No Worker invocations recorded for \(scriptName) in the selected time range."
                        )
                        .frame(minHeight: DesignTokens.Layout.analyticsStateMinHeight)
                    }
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            } else {
                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.section) {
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
                    .padding(.horizontal, DesignTokens.Spacing.page)
                    .padding(.top, DesignTokens.Spacing.xs)
                    .padding(.bottom, DesignTokens.Spacing.tabBarClearance)
                    // Cards keep their intrinsic height (chart 220/200 + header);
                    // without this a chart card could be vertically compressed
                    // down to little more than its x-axis labels.
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(viewModel.isLoading ? DesignTokens.Opacity.secondary : DesignTokens.Opacity.opaque)
                    .animation(DesignTokens.Motion.standard, value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            }
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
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
        VStack(spacing: DesignTokens.Spacing.lg) {
            // No subtitle: it repeated the navigation title verbatim.
            ResourceHeaderCard(
                systemImage: AppSymbol.workers,
                title: scriptName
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
                value: viewModel.totalRequests > 0
                    ? "\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms" : nil,
                systemImage: AppSymbol.timer
            ),
            StatTileItem(
                id: "max-cpu",
                title: Text("Max CPU (P99)"),
                value: viewModel.totalRequests > 0
                    ? "\(viewModel.maxCpuP99.formatted(.number.precision(.fractionLength(2)))) ms" : nil,
                systemImage: AppSymbol.requests
            )
        ])
    }

    // MARK: - 5. Insights & Summary

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Image(systemName: AppSymbol.sparkles)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(themeAccent)
                    .accessibilityHidden(true)
                Text("Worker Performance Summary")
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
            }

            HStack {
                Text("Subrequest Ratio")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                let ratio = viewModel.totalRequests > 0 ? Double(viewModel.totalSubrequests) / Double(viewModel.totalRequests) : 0
                Text("\(ratio.formatted(.number.precision(.fractionLength(1)))) subrequests / req")
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            HStack {
                Text("Execution Health")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                (viewModel.totalRequests == 0
                    ? Text("Unknown")
                    : (viewModel.totalErrors == 0
                        ? Text("Fully Operational")
                        : Text("\(viewModel.totalErrors) Exceptions Detected")))
                    .capsuleBadge(
                        viewModel.totalRequests == 0 ? .neutral
                            : (viewModel.totalErrors == 0 ? .success : .warning)
                    )
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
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

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: AppSymbol.traffic)
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(themeAccent)
                            .accessibilityHidden(true)
                        Text("Invocations Traffic")
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    }

                    HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.sm) {
                        Text(verbatim: MetricFormatters.compactNumber(selectedPoint?.requests ?? viewModel.totalRequests))
                            .font(DesignTokens.Typography.title.weight(DesignTokens.Weight.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                        Text(selectedPoint != nil ? LocalizedStringKey("requests") : LocalizedStringKey("total"))
                            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if let selected = selectedPoint, selected.errors > 0 {
                            Text("(\(selected.errors) errors)")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                                .foregroundStyle(StatusTone.error.textColor)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }

                Spacer()

                if let selected = selectedPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(DesignTokens.Typography.caption2.monospacedDigit().weight(DesignTokens.Weight.semibold))
                        .capsuleBadge(.accent)
                } else {
                    Text("Drag to Inspect")
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(minHeight: DesignTokens.Layout.chartReadoutMinHeight)

            Chart {
                ForEach(viewModel.dataPoints) { pt in
                    AreaMark(
                        x: .value("Time", pt.date),
                        y: .value("Requests", pt.requests)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [themeAccent.opacity(DesignTokens.Opacity.medium), themeAccent.opacity(DesignTokens.Opacity.hidden)],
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
                    .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)

                    if pt.errors > 0 {
                        BarMark(
                            x: .value("Time", pt.date),
                            y: .value("Errors", pt.errors),
                            width: .fixed(6)
                        )
                        .foregroundStyle(StatusTone.error.color.opacity(DesignTokens.Opacity.nearOpaque))
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous))
                    }
                }

                if let selected = selectedPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("Requests", selected.requests)
                    )
                    .symbol {
                        ZStack {
                            Circle()
                                .fill(themeAccent.opacity(DesignTokens.Opacity.muted))
                                .frame(width: DesignTokens.Layout.legendHalo, height: DesignTokens.Layout.legendHalo)
                            Circle()
                                .fill(Color.white)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                                .shadow(color: themeAccent, radius: DesignTokens.Shadow.smallRadius)
                            Circle()
                                .stroke(themeAccent, lineWidth: DesignTokens.Stroke.thick)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                        }
                    }
                }
            }
            .id("worker_invocations_\(viewModel.loadedDays)")
            .frame(maxWidth: .infinity)
            .frame(height: DesignTokens.Layout.chartHeight)
            .accessibilityLabel(Text("Invocations Traffic"))
            .accessibilityValue(Text(verbatim: MetricFormatters.compactNumber(viewModel.totalRequests)))
            .layoutPriority(1)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let count = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: MetricFormatters.compactNumber(count))
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                                .frame(width: DesignTokens.Touch.minimum, alignment: .trailing)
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
                            DragGesture(minimumDistance: 12)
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
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    private var cpuLatencyLineChartCard: some View {
        let maxCpu = viewModel.dataPoints.map { max($0.cpuP50, $0.cpuP99) }.max() ?? 10.0
        // Headroom above the peak so the top line is not clipped by the plot.
        let yUpper = max(2.0, maxCpu * 1.25)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Title row carries the legend / scrub date; the value row below
            // gets the card's full width. Sharing one row squeezed
            // "1.59 ms avg P50 • … ms max P99" until every word wrapped.
            HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Image(systemName: AppSymbol.workers)
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(themeAccent)
                        .accessibilityHidden(true)
                    Text("CPU Execution Time")
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                }

                Spacer(minLength: DesignTokens.Spacing.md)

                if let selected = selectedCpuPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(DesignTokens.Typography.caption2.monospacedDigit().weight(DesignTokens.Weight.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .capsuleBadge(.accent)
                } else {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        Label("P50", systemImage: AppSymbol.legendDot)
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(themeAccent)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Label("P99", systemImage: AppSymbol.legendDot)
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(StatusTone.warning.textColor)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }

            // Value + unit + label stay on one line each; the row scales
            // down slightly instead of wrapping in longer localizations.
            HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.sm) {
                Text("\((selectedCpuPoint?.cpuP50 ?? viewModel.avgCpuP50).formatted(.number.precision(.fractionLength(2)))) ms")
                    .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                    .foregroundStyle(themeAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                    .layoutPriority(1)
                Text(selectedCpuPoint != nil ? LocalizedStringKey("P50") : LocalizedStringKey("avg P50"))
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(verbatim: "•")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text("\((selectedCpuPoint?.cpuP99 ?? viewModel.maxCpuP99).formatted(.number.precision(.fractionLength(2)))) ms")
                    .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                    .foregroundStyle(StatusTone.warning.textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                    .layoutPriority(1)
                Text(selectedCpuPoint != nil ? LocalizedStringKey("P99") : LocalizedStringKey("max P99"))
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: DesignTokens.Spacing.none)
            }

            Chart {
                // P50 and P99 must be separate series. Without `series:`,
                // Swift Charts connects every LineMark in order into ONE
                // line — P50(t) -> P99(t) -> P50(t+1) -> … — which is the
                // dense sawtooth. Segments also break over idle buckets
                // (cpu == 0 means no sample, not 0 ms), and straight
                // segments replace monotone smoothing, which invented
                // curves between hourly quantiles.
                ForEach(Array(cpuSegments(\.cpuP50).enumerated()), id: \.offset) { segment in
                    ForEach(segment.element) { pt in
                        if segment.element.count == 1 {
                            PointMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P50", pt.cpuP50)
                            )
                            .foregroundStyle(themeAccent)
                            .symbolSize(36)
                        } else {
                            LineMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P50", pt.cpuP50),
                                series: .value("Series", "P50-\(segment.offset)")
                            )
                            .foregroundStyle(themeAccent)
                            .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.linear)
                        }
                    }
                }

                ForEach(Array(cpuSegments(\.cpuP99).enumerated()), id: \.offset) { segment in
                    ForEach(segment.element) { pt in
                        if segment.element.count == 1 {
                            PointMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P99", pt.cpuP99)
                            )
                            .foregroundStyle(StatusTone.warning.textColor)
                            .symbolSize(36)
                        } else {
                            LineMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P99", pt.cpuP99),
                                series: .value("Series", "P99-\(segment.offset)")
                            )
                            .foregroundStyle(StatusTone.warning.textColor)
                            .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.thick, lineCap: .round, lineJoin: .round, dash: [4, 3]))
                            .interpolationMethod(.linear)
                        }
                    }
                }

                if let selected = selectedCpuPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("CPU P50", selected.cpuP50)
                    )
                    .symbol {
                        Circle()
                            .fill(Color.white)
                            .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                            .overlay(Circle().stroke(themeAccent, lineWidth: DesignTokens.Stroke.thick))
                            .shadow(color: themeAccent, radius: DesignTokens.Shadow.smallRadius)
                    }
                }
            }
            .id("worker_cpu_\(viewModel.loadedDays)")
            .frame(maxWidth: .infinity)
            .frame(height: DesignTokens.Layout.chartHeight)
            .accessibilityLabel(Text("CPU Execution Time"))
            .accessibilityValue(Text("\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms"))
            .layoutPriority(1)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let count = value.as(Double.self) {
                        AxisValueLabel {
                            Text("\(count.formatted(.number.precision(.fractionLength(1)))) ms")
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                                .frame(width: DesignTokens.Layout.valueColumnWidth, alignment: .trailing)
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
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        let sampled = viewModel.dataPoints.filter { $0.requests > 0 && $0.cpuP50 > 0 }
                                        if let closest = findClosestWorkerPoint(for: date, in: sampled) {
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
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }
}
