import SwiftUI

// MARK: - DashboardView

/// Home tab: account summary, "Needs Attention", resource overview, 24 h traffic, tool shortcuts
/// and recent domains. One column on iPhone, two columns on iPad (regular width).
struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()
    @ObservedObject private var accountManager = AccountManager.shared
    @ObservedObject private var toolUsage = ToolUsageStore.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingAccountSheet = false
    @State private var showingAddZone = false

    private static let attentionAnchor = "dashboard-attention"

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    content(scrollToAttention: {
                        if reduceMotion {
                            proxy.scrollTo(Self.attentionAnchor, anchor: .top)
                        } else {
                            withAnimation { proxy.scrollTo(Self.attentionAnchor, anchor: .top) }
                        }
                    })
                    .padding(.horizontal, LayoutSpacing.page)
                    .padding(.top, 8)
                    .padding(.bottom, LayoutSpacing.tabBarClearance)
                    .readableContentWidth()
                }
                .background(Color(uiColor: .systemGroupedBackground))
                .refreshable {
                    await viewModel.fetchDashboard(isRefresh: true)
                }
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingAccountSheet) {
                AccountsView()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingAddZone) {
                AddZoneView()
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
    private func content(scrollToAttention: @escaping () -> Void) -> some View {
        let summary = DashboardSummaryCard(
            viewModel: viewModel,
            email: accountManager.activeEmail,
            onSwitchAccount: {
                HapticManager.selection()
                showingAccountSheet = true
            },
            onShowAttention: scrollToAttention
        )
        let attention = DashboardAttentionCard(
            items: viewModel.attentionItems,
            isChecked: viewModel.attentionChecked,
            zones: viewModel.zones,
            pagesProjects: viewModel.pages,
            accountId: viewModel.selectedAccount?.id
        )
        .id(Self.attentionAnchor)
        let resources = DashboardResourcesSection(viewModel: viewModel)
        let traffic = DashboardZoneTrafficChartView(viewModel: viewModel)
        let tools = toolsSection
        let recent = DashboardRecentZonesSection(viewModel: viewModel) {
            HapticManager.selection()
            showingAddZone = true
        }

        if sizeClass == .regular {
            HStack(alignment: .top, spacing: LayoutSpacing.section) {
                VStack(spacing: LayoutSpacing.section) {
                    summary
                    attention
                    resources
                }
                VStack(spacing: LayoutSpacing.section) {
                    traffic
                    tools
                    recent
                }
            }
        } else {
            VStack(spacing: LayoutSpacing.section) {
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
        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
            SectionHeaderBar(title: "Tools") {
                NavigationLink {
                    NetworkToolsView(embeddedInNavigation: true)
                } label: {
                    HStack(spacing: 2) {
                        Text("All Tools")
                        Image(systemName: AppSymbol.disclosure)
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(.tint)
            }
            ToolShortcutRow(tools: NetworkToolsView.DiagnosticToolType.shortcuts(from: toolUsage.log))
        }
    }
}
