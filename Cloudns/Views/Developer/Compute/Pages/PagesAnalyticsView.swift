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

                        // 5. Pages Architecture & Deployment Insights Card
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
        VStack(spacing: 12) {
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
                    .font(.caption)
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
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }

    // MARK: - 6. Insights & Summary

    private var insightsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: AppSymbol.sparkles)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themeAccent)
                    .accessibilityHidden(true)
                Text("Pages Edge & Pipeline Summary")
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
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }

    // MARK: - Helpers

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
