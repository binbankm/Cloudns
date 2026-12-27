import SwiftUI

// MARK: - DeveloperHubView

// Apple HIG Compliant Compute, Storage & AI Command Center

struct DeveloperHubView: View {
    @StateObject private var viewModel = DeveloperHubViewModel()

    /// Safe accountId – always resolved from a validated Account object.
    /// Never passes an empty string to child views.
    private var accountId: String {
        viewModel.selectedAccount?.id ?? ""
    }

    private var isAccountReady: Bool {
        !(viewModel.selectedAccount?.id ?? "").isEmpty
    }

    let embeddedInNavigation: Bool

    init(embeddedInNavigation: Bool = false) {
        self.embeddedInNavigation = embeddedInNavigation
    }

    var body: some View {
        if embeddedInNavigation {
            hubContent
                .navigationBarTitleDisplayMode(.inline)
        } else {
            NavigationStack {
                hubContent
                    .navigationBarTitleDisplayMode(.large)
            }
        }
    }

    private var hubContent: some View {
        contentView
            .navigationTitle("Platform")
            .stableNavigationBarBackground()
            .onReceive(NotificationCenter.default.publisher(for: .accountSwitched)) { _ in
                viewModel.resetState()
                Task { await viewModel.fetchOverview(isRefresh: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .localCachePurged)) { _ in
                viewModel.resetState()
                Task { await viewModel.fetchOverview(isRefresh: true) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .appWillEnterForeground)) { _ in
                if viewModel.isStale {
                    Task { await viewModel.fetchOverview(isRefresh: true) }
                }
            }
            .task {
                await viewModel.fetchOverview(isRefresh: false)
            }
    }

    @ViewBuilder
    private var contentView: some View {
        // Unified card page (radius-18 cards, page margin 16, section gap 24)
        // like the other tab roots; refresh and account gating are unchanged.
        UnifiedCardPage(onRefresh: { await viewModel.fetchOverview(isRefresh: true) }) {
            if !isAccountReady {
                if viewModel.isLoading || viewModel.errorMessage != nil {
                    UnifiedLoadStatusCard(
                        isLoading: viewModel.isLoading,
                        hasFetchedData: viewModel.hasFetchedData,
                        errorMessage: viewModel.errorMessage
                    ) {
                        Task { await viewModel.fetchOverview(isRefresh: true) }
                    }
                } else {
                    // Every row below is disabled without an account; say why
                    // instead of presenting a page of unexplained gray rows.
                    UnifiedCardGroup {
                        InlineEmptyRow("Select an account to use these services.")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .unifiedCardRow()
                    }
                }
            }

            ForEach(Self.catalog) { section in
                UnifiedCardSection(title: Text(section.title)) {
                    UnifiedCardRows(items: section.entries) { entry in
                        NavigationLink {
                            entry.destination(accountId)
                        } label: {
                            DeveloperHubRowView(
                                icon: entry.icon,
                                title: entry.title,
                                subtitle: entry.subtitle
                            )
                            .unifiedCardRow()
                            // A card page does not gray disabled rows the way
                            // a list did; dim them explicitly.
                            .opacity(isAccountReady ? 1 : DesignTokens.Opacity.disabled)
                        }
                        .buttonStyle(.plain)
                        .disabled(!isAccountReady)
                    }
                }
            }
        }
    }

    // MARK: - Catalog

    private struct HubSection: Identifiable {
        let title: LocalizedStringResource
        let entries: [HubEntry]

        var id: String { String(localized: title) }
    }

    private struct HubEntry: Identifiable {
        let icon: String
        let title: LocalizedStringResource
        let subtitle: LocalizedStringResource
        /// English title, the stable identity across languages.
        let titleKey: String
        let destination: (String) -> AnyView

        var id: String { titleKey }
    }

    private static let catalog: [HubSection] = [
        HubSection(title: "Compute & Applications", entries: [
            HubEntry(
                icon: AppIcon.workers.symbol,
                title: "Workers",
                subtitle: "Serverless edge functions & microservices",
                titleKey: "Workers",
                destination: { AnyView(WorkersListView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.pages.symbol,
                title: "Pages",
                subtitle: "Static site hosting & full-stack web apps",
                titleKey: "Pages",
                destination: { AnyView(PagesProjectsListView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.queues.symbol,
                title: "Queues",
                subtitle: "Asynchronous message queue delivery",
                titleKey: "Queues",
                destination: { AnyView(QueuesView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.durableObjects.symbol,
                title: "Durable Objects",
                subtitle: "Coordinated edge state namespaces",
                titleKey: "Durable Objects",
                destination: { AnyView(DurableObjectsView(accountId: $0)) }
            )
        ]),
        HubSection(title: "Storage & Databases", entries: [
            HubEntry(
                icon: AppIcon.r2.symbol,
                title: "R2 Object Storage",
                subtitle: "Zero egress fee S3-compatible storage",
                titleKey: "R2 Object Storage",
                destination: { AnyView(R2BucketsView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.kvAndD1.symbol,
                title: "KV & D1 Databases",
                subtitle: "Global low-latency key-value & SQL",
                titleKey: "KV & D1 Databases",
                destination: { AnyView(KVBrowserView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.hyperdrive.symbol,
                title: "Hyperdrive",
                subtitle: "Regional database connection acceleration",
                titleKey: "Hyperdrive",
                destination: { AnyView(HyperdriveView(accountId: $0)) }
            )
        ]),
        HubSection(title: "AI & Machine Learning", entries: [
            HubEntry(
                icon: AppIcon.workersAI.symbol,
                title: "Workers AI",
                subtitle: "Serverless LLM & vision model inference",
                titleKey: "Workers AI",
                destination: { AnyView(WorkersAIView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.aiGateway.symbol,
                title: "AI Gateway",
                subtitle: "Observability, rate limiting & caching",
                titleKey: "AI Gateway",
                destination: { AnyView(AIGatewayView(accountId: $0)) }
            )
        ]),
        HubSection(title: "Zero Trust & Security", entries: [
            HubEntry(
                icon: AppIcon.tunnels.symbol,
                title: "Cloudflare Tunnels",
                subtitle: "Secure internal server ingress",
                titleKey: "Cloudflare Tunnels",
                destination: { AnyView(TunnelsListView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.access.symbol,
                title: "Access Applications",
                subtitle: "Zero Trust identity & security policies",
                titleKey: "Access Applications",
                destination: { AnyView(AccessAppsView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.gatewayRules.symbol,
                title: "Gateway Rules",
                subtitle: "DNS, HTTP & Network firewall policies",
                titleKey: "Gateway Rules",
                destination: { AnyView(GatewayRulesView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.accessGroups.symbol,
                title: "Access Groups",
                subtitle: "Reusable Zero Trust rule groups",
                titleKey: "Access Groups",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.accessGroups(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.identityProviders.symbol,
                title: "Identity Providers",
                subtitle: "Login methods for Access applications",
                titleKey: "Identity Providers",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.identityProviders(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.gatewayLists.symbol,
                title: "Gateway Lists",
                subtitle: "Domain, IP and email lists for Gateway policies",
                titleKey: "Gateway Lists",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.gatewayLists(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.tunnelRoutes.symbol,
                title: "Tunnel Private Routes",
                subtitle: "Private network CIDR routes via tunnels",
                titleKey: "Tunnel Private Routes",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.tunnelRoutes(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.networkSettings.symbol,
                title: "Virtual Networks",
                subtitle: "Isolated private networks for tunnel routes",
                titleKey: "Virtual Networks",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.virtualNetworks(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.turnstile.symbol,
                title: "Turnstile Captcha",
                subtitle: "Smart bot detection without puzzles",
                titleKey: "Turnstile Captcha",
                destination: { AnyView(TurnstileWidgetsView(accountId: $0)) }
            )
        ]),
        HubSection(title: "Rules & Notifications", entries: [
            HubEntry(
                icon: AppIcon.logpush.symbol,
                title: "Logpush",
                subtitle: "Push account logs to storage (usage-based billing)",
                titleKey: "Logpush",
                destination: { AnyView(ResourceListView(spec: AccountResourceSpecs.logpushJobs(accountId: $0))) }
            ),
            HubEntry(
                icon: AppIcon.bulkRedirects.symbol,
                title: "Bulk Redirects",
                subtitle: "High-volume URL redirects at account level",
                titleKey: "Bulk Redirects",
                destination: { AnyView(BulkRedirectListsView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.notifications.symbol,
                title: "Notification Alerts",
                subtitle: "Incident policies & webhook destinations",
                titleKey: "Notification Alerts",
                destination: { AnyView(AlertingView(accountId: $0)) }
            )
        ]),
        HubSection(title: "Account", entries: [
            HubEntry(
                icon: AppIcon.registrar.symbol,
                title: "Registrar",
                subtitle: "Auto-renew, registrar lock, and WHOIS privacy",
                titleKey: "Registrar",
                destination: { AnyView(RegistrarDomainsView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.members.symbol,
                title: "Members",
                subtitle: "Invite members and manage roles",
                titleKey: "Members",
                destination: { AnyView(AccountMembersView(accountId: $0)) }
            ),
            HubEntry(
                icon: AppIcon.auditLogs.symbol,
                title: "Audit Logs",
                subtitle: "Account change history & actor records",
                titleKey: "Audit Logs",
                destination: { _ in AnyView(AuditLogsView()) }
            )
        ])
    ]
}

// MARK: - DeveloperHubRowView (Inlined & Cohesive)

struct DeveloperHubRowView: View {
    let icon: String
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource
    var badgeText: String?

    var body: some View {
        UnifiedEntryRow(
            title: Text(title),
            subtitle: Text(subtitle),
            systemImage: icon,
            // Stable, language-independent handle for UI tests.
            identifier: "hub-\(icon)"
        ) {
            if let badgeText = badgeText {
                Text(verbatim: badgeText)
                    .capsuleBadge(.neutral)
            }
        }
    }
}
