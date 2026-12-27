import SwiftUI

// MARK: - DashboardView

/// Home tab: account summary, "Needs Attention", resource overview, 24 h traffic, tool shortcuts
/// and recent domains. One column on iPhone, two columns on iPad (regular width).
struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @ObservedObject private var accountManager = AccountManager.shared
    @ObservedObject private var toolUsage = ToolUsageStore.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showingAccountSheet = false
    @State private var showingAddZone = false

    var body: some View {
        NavigationStack {
            UnifiedCardPage(onRefresh: { await viewModel.fetchDashboard(isRefresh: true) }) {
                content
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .stableNavigationBarBackground()
            .sheet(isPresented: $showingAccountSheet) {
                AccountsView()
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingAddZone) {
                AddZoneView()
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
            }
            .onReceive(NotificationCenter.default.publisher(for: .accountSwitched)) { _ in
                viewModel.resetState()
                Task { await viewModel.fetchDashboard(isRefresh: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .cloudflareAccountChanged)) { _ in
                Task { await viewModel.handleAccountChanged() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .localCachePurged)) { _ in
                viewModel.resetState()
                Task { await viewModel.fetchDashboard(isRefresh: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .appWillEnterForeground)) { _ in
                if viewModel.isStale {
                    Task { await viewModel.fetchDashboard(isRefresh: true) }
                }
            }
            .onAppear {
                viewModel.refreshRecentZones()
            }
            .task {
                await viewModel.fetchDashboard(isRefresh: false)
            }
        }
    }

    // MARK: Layout

    @ViewBuilder
    private var content: some View {
        let summary = DashboardSummaryCard(
            viewModel: viewModel,
            email: accountManager.activeEmail,
            onSwitchAccount: {
                HapticManager.selection()
                showingAccountSheet = true
            }
        )
        let attention = DashboardAttentionCard(
            items: viewModel.attentionItems,
            isChecked: viewModel.attentionChecked,
            checkFailed: viewModel.attentionCheckFailed,
            onRetry: { Task { await viewModel.fetchDashboard(isRefresh: true) } },
            zones: viewModel.zones,
            pagesProjects: viewModel.pages,
            accountId: viewModel.selectedAccount?.id
        )
        let resources = DashboardResourcesSection(viewModel: viewModel)
        let traffic = DashboardZoneTrafficChartView(viewModel: viewModel)
        let tools = toolsSection
        let recent = DashboardRecentZonesSection(viewModel: viewModel) {
            HapticManager.selection()
            showingAddZone = true
        }

        if sizeClass == .regular {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.section) {
                VStack(spacing: DesignTokens.Spacing.section) {
                    summary
                    attention
                    resources
                }
                .frame(maxWidth: .infinity, alignment: .top)
                VStack(spacing: DesignTokens.Spacing.section) {
                    traffic
                    tools
                    recent
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        } else {
            VStack(spacing: DesignTokens.Spacing.section) {
                summary
                attention
                resources
                traffic
                tools
                recent
            }
        }
    }

    /// Four shortcuts: recently used tools first, then the defaults. Same row as the Tools tab.
    private var toolsSection: some View {
        UnifiedCardSection(title: "Tools", trailing: {
            NavigationLink {
                NetworkToolsView(embeddedInNavigation: true)
            } label: {
                HStack(spacing: DesignTokens.Spacing.xxs) {
                    Text("All Tools")
                    Image(systemName: AppSymbol.disclosure)
                        .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
            }
            .foregroundStyle(.tint)
        }) {
            ToolShortcutRow(tools: NetworkToolsView.DiagnosticToolType.shortcuts(from: toolUsage.log))
        }
    }
}
