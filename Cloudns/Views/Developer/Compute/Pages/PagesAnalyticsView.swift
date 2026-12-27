import Charts
import SwiftUI

// MARK: - PagesAnalyticsView

// Apple HIG Compliant Cloudflare Pages Analytics, Functions Invocations, CPU Time & Pipeline Telemetry

public struct PagesAnalyticsView: View {
    @Environment(\.themeAccent) var themeAccent
    public let accountId: String
    public let projectName: String

    @StateObject var viewModel: PagesAnalyticsViewModel

    // Interactive Scrubbing States
    @State var selectedPoint: AggregatedWorkerDataPoint?
    @State var selectedCpuPoint: AggregatedWorkerDataPoint?

    public init(accountId: String, projectName: String) {
        self.accountId = accountId
        self.projectName = projectName
        _viewModel = StateObject(wrappedValue: PagesAnalyticsViewModel(accountId: accountId, projectName: projectName))
    }

    var isHourlyData: Bool {
        if let first = viewModel.dataPoints.first {
            return first.timestamp.contains("T") || first.timestamp.contains(":")
        }
        return viewModel.loadedDays == 1
    }

    var chartXRange: ClosedRange<Date> {
        if let first = viewModel.dataPoints.first?.date,
           let last = viewModel.dataPoints.last?.date {
            if first < last {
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

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // 1. Unified Header & Time Range Picker Bar
            headerBar
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.top, DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.md)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Pages Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty && viewModel.deployments.isEmpty {
                ScrollView {
                    if let errorMessage = viewModel.errorMessage {
                        NativeErrorStateView(title: "Pages Analytics", message: errorMessage) {
                            Task { await viewModel.fetchAnalytics(isRefresh: true) }
                        }
                        .frame(minHeight: DesignTokens.Layout.analyticsStateMinHeight)
                    } else {
                        NativeEmptyStateView(
                            title: "No Pages Data",
                            systemImage: AppSymbol.traffic,
                            description: "No Functions invocations or deployments recorded for \(projectName) in the selected time range."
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

                        // 3. Pages Functions Invocations Line & Area Chart
                        if !viewModel.dataPoints.isEmpty {
                            functionsLineChartCard
                            cpuLatencyLineChartCard
                        }

                        // 4. Deployments Pipeline Distribution
                        deploymentsBreakdownCard
                    }
                    .padding(.horizontal, DesignTokens.Spacing.page)
                    .padding(.bottom, DesignTokens.Spacing.tabBarClearance)
                    .opacity(viewModel.isLoading ? DesignTokens.Opacity.secondary : DesignTokens.Opacity.opaque)
                    .animation(DesignTokens.Motion.standard, value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(isRefresh: true)
                }
            }
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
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
        VStack(spacing: DesignTokens.Spacing.lg) {
            ResourceHeaderCard(
                systemImage: AppSymbol.pages,
                title: projectName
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
            )
        ])
    }

    // MARK: - 5. Deployments Pipeline Card

    private var deploymentsBreakdownCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            HStack {
                Image(systemName: AppSymbol.sync)
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(themeAccent)
                Text("Deployments Pipeline")
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.Spacing.xl) { deploymentBars }
                VStack(spacing: DesignTokens.Spacing.grid) { deploymentBars }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    @ViewBuilder
    private var deploymentBars: some View {
        // Production Bar
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack {
                Circle().fill(themeAccent).frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                Text("Production")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.productionDeploymentsCount)")
                    .font(DesignTokens.Typography.headline.monospacedDigit())
            }
            ProgressView(
                value: Double(viewModel.productionDeploymentsCount),
                total: max(1, Double(viewModel.deployments.count))
            )
            .tint(themeAccent)
        }
        .padding(DesignTokens.Spacing.lg)
        .background(DesignTokens.Colors.page)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))

        // Preview Bar
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack {
                Circle().fill(themeAccent.opacity(DesignTokens.Opacity.disabled)).frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                Text("Preview")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(viewModel.previewDeploymentsCount)")
                    .font(DesignTokens.Typography.headline.monospacedDigit())
            }
            ProgressView(
                value: Double(viewModel.previewDeploymentsCount),
                total: max(1, Double(viewModel.deployments.count))
            )
            .tint(themeAccent.opacity(DesignTokens.Opacity.disabled))
        }
        .padding(DesignTokens.Spacing.lg)
        .background(DesignTokens.Colors.page)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))
    }

    // MARK: - Helpers

    /// Contiguous runs of buckets with a CPU sample (cpu == 0 means idle).
    func cpuSegments(_ value: KeyPath<AggregatedWorkerDataPoint, Double>) -> [[AggregatedWorkerDataPoint]] {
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

    func formattedPointDate(_ point: AggregatedWorkerDataPoint) -> String {
        DateFormatters.formatChartDetailDate(point.date, isHourly: isHourlyData)
    }

    func findClosestWorkerPoint(for date: Date, in points: [AggregatedWorkerDataPoint]) -> AggregatedWorkerDataPoint? {
        guard !points.isEmpty else { return nil }
        return points.min(by: {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        })
    }
}
