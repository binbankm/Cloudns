import Charts
import SwiftUI

// MARK: - PagesAnalyticsView

// Apple HIG Compliant Cloudflare Pages Analytics, Functions Invocations, CPU Time & Pipeline Telemetry

public struct PagesAnalyticsView: View {
    @Environment(\.themeAccent) private var themeAccent
    public let accountId: String
    public let projectName: String

    @StateObject private var viewModel: PagesAnalyticsViewModel

    // Interactive Scrubbing States
    @State private var selectedPoint: AggregatedWorkerDataPoint?
    @State private var selectedCpuPoint: AggregatedWorkerDataPoint?

    public init(accountId: String, projectName: String) {
        self.accountId = accountId
        self.projectName = projectName
        _viewModel = StateObject(wrappedValue: PagesAnalyticsViewModel(accountId: accountId, projectName: projectName))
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
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 8)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Pages Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty && viewModel.deployments.isEmpty {
                ScrollView {
                    if let errorMessage = viewModel.errorMessage {
                        NativeErrorStateView(title: "Pages Analytics", message: errorMessage) {
                            Task { await viewModel.fetchAnalytics(isRefresh: true) }
                        }
                        .frame(minHeight: 450)
                    } else {
                        NativeEmptyStateView(
                            title: "No Pages Data",
                            systemImage: AppSymbol.traffic,
                            description: "No Functions invocations or deployments recorded for \(projectName) in the selected time range."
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
                        // 2. 4 Key Metrics Cards Grid
                        metricsGrid

                        // 3. Pages Functions Invocations Line & Area Chart
                        if !viewModel.dataPoints.isEmpty {
                            functionsLineChartCard
                            cpuLatencyLineChartCard
                        }

                        // 4. Deployments Pipeline Distribution
                        deploymentsBreakdownCard

                        // 5. Pages Architecture & Deployment Insights Card
                        insightsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .opacity(viewModel.isLoading ? 0.6 : 1.0)
                    .animation(.easeInOut(duration: 0.2), value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Pages Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchAnalytics()
            }
        }
    }

    // MARK: - 1. Header Bar

    private var headerBar: some View {
        VStack(spacing: 10) {
            ResourceHeaderCard(
                systemImage: AppSymbol.pages,
                title: projectName,
                subtitle: String(localized: "Pages Analytics")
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

    // MARK: - 2. Key Metrics Grid

    private var metricsGrid: some View {
        StatTileGrid(items: [
            StatTileItem(
                id: "invocations",
                title: Text("Functions Invocations"),
                value: MetricFormatters.compactNumber(viewModel.totalRequests),
                systemImage: AppSymbol.hyperdrive,
                caption: Text("\(MetricFormatters.compactNumber(viewModel.totalSubrequests)) Subrequests")
            ),
            StatTileItem(
                id: "errors",
                title: Text("Functions Errors"),
                value: MetricFormatters.compactNumber(viewModel.totalErrors),
                systemImage: AppSymbol.warning,
                caption: viewModel.totalRequests > 0
                    ? Text(
                        "\((viewModel.errorRatePercentage / 100.0).formatted(.percent.precision(.fractionLength(1)))) Error Rate"
                    )
                    : nil,
                tone: viewModel.totalErrors > 0 ? .error : nil
            ),
            StatTileItem(
                id: "deploy-success",
                title: Text("Deploy Success Rate"),
                // No deployments in range: the rate is unknown, never a made-up 100%.
                value: viewModel.deployments.isEmpty
                    ? nil
                    : (viewModel.deploymentSuccessRate / 100.0).formatted(.percent.precision(.fractionLength(0))),
                systemImage: AppSymbol.certificate,
                caption: Text("\(viewModel.deployments.count) Total Deploys")
            ),
            StatTileItem(
                id: "domains",
                title: Text("Active Domains"),
                value: "\(viewModel.customDomainsCount)",
                systemImage: AppSymbol.domain,
                caption: Text("Custom Domains")
            )
        ])
    }

    // MARK: - 5. Deployments Pipeline Card

    private var deploymentsBreakdownCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: AppSymbol.sync)
                    .font(.subheadline)
                    .foregroundStyle(themeAccent)
                Text("Deployments Pipeline")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text("Branch Breakdown")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                // Production Bar
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(themeAccent).frame(width: 8, height: 8)
                        Text("Production")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(viewModel.productionDeploymentsCount)")
                            .font(.headline.monospacedDigit())
                    }
                    ProgressView(
                        value: Double(viewModel.productionDeploymentsCount),
                        total: max(1, Double(viewModel.deployments.count))
                    )
                    .tint(themeAccent)
                }
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: CardStyle.innerCornerRadius, style: .continuous))

                // Preview Bar
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(themeAccent.opacity(0.45)).frame(width: 8, height: 8)
                        Text("Preview")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(viewModel.previewDeploymentsCount)")
                            .font(.headline.monospacedDigit())
                    }
                    ProgressView(
                        value: Double(viewModel.previewDeploymentsCount),
                        total: max(1, Double(viewModel.deployments.count))
                    )
                    .tint(themeAccent.opacity(0.45))
                }
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: CardStyle.innerCornerRadius, style: .continuous))
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }

    // MARK: - 6. Insights & Summary

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Pages Edge & Pipeline Summary", systemImage: AppSymbol.sparkles)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themeAccent)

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
                Text("Edge Functions Status")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.totalRequests == 0 {
                    // No traffic in range: health is unknown, not "fully operational".
                    Text("Unknown").capsuleBadge(.neutral)
                } else {
                    (viewModel.totalErrors == 0
                        ? Text("Fully Operational")
                        : Text("\(viewModel.totalErrors) Invocations Failed"))
                        .capsuleBadge(viewModel.totalErrors == 0 ? .success : .warning)
                }
            }

            Divider()

            HStack {
                Text("Deployment Pipeline")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if viewModel.deployments.isEmpty {
                    Text("Unknown").capsuleBadge(.neutral)
                } else {
                    Text(
                        "\((viewModel.deploymentSuccessRate / 100.0).formatted(.percent.precision(.fractionLength(1)))) Success Rate"
                    )
                    .capsuleBadge(viewModel.deploymentSuccessRate >= 100 ? .success : .warning)
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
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

extension PagesAnalyticsView {
    // MARK: - 3. Functions Invocations Line Chart

    private var functionsLineChartCard: some View {
        let maxReq = viewModel.dataPoints.map { $0.requests }.max() ?? 10
        let yUpper = max(10.0, Double(maxReq) * 1.18)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: AppSymbol.traffic)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(themeAccent)
                        Text("Functions Traffic")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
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
                        .font(.caption2.weight(.medium))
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
            .id("pages_functions_\(viewModel.loadedDays)")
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
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }

    // MARK: - 4. CPU Execution Latency Chart

    private var cpuLatencyLineChartCard: some View {
        let maxCpu = viewModel.dataPoints.map { max($0.cpuP50, $0.cpuP99) }.max() ?? 10.0
        let yUpper = max(2.0, maxCpu * 1.18)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: AppSymbol.workers)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(themeAccent)
                        Text("CPU Execution Time")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }

                    if let selected = selectedCpuPoint {
                        HStack(alignment: .lastTextBaseline, spacing: 8) {
                            Text("\(selected.cpuP50.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(.primary)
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
                                .foregroundStyle(.primary)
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
            .id("pages_cpu_\(viewModel.loadedDays)")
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
                    if let ms = value.as(Double.self) {
                        AxisValueLabel {
                            Text("\(ms.formatted(.number.precision(.fractionLength(1)))) ms")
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
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }
}
