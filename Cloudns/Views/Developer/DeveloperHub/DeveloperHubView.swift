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
        List {
            if !isAccountReady {
                InlineLoadStatusSection(
                    isLoading: viewModel.isLoading,
                    hasFetchedData: viewModel.hasFetchedData,
                    errorMessage: viewModel.errorMessage
                ) {
                    Task { await viewModel.fetchOverview(isRefresh: true) }
                }
            }

            // MARK: - Compute

            Section("Compute & Applications") {
                NavigationLink {
                    WorkersListView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.workers.symbol,
                        title: "Workers",
                        subtitle: "Serverless edge functions & microservices"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    PagesProjectsListView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.pages.symbol,
                        title: "Pages",
                        subtitle: "Static site hosting & full-stack web apps"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    QueuesView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.queues.symbol,
                        title: "Queues",
                        subtitle: "Asynchronous message queue delivery",
                        badgeText: String(localized: "Free tier")
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    DurableObjectsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.durableObjects.symbol,
                        title: "Durable Objects",
                        subtitle: "Coordinated edge state namespaces",
                        badgeText: String(localized: "Free tier")
                    )
                }
                .disabled(!isAccountReady)
            }

            // MARK: - Storage

            Section("Storage & Databases") {
                NavigationLink {
                    R2BucketsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.r2.symbol,
                        title: "R2 Object Storage",
                        subtitle: "Zero egress fee S3-compatible storage"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    KVBrowserView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.kvAndD1.symbol,
                        title: "KV & D1 Databases",
                        subtitle: "Global low-latency key-value & SQL"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    HyperdriveView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.hyperdrive.symbol,
                        title: "Hyperdrive",
                        subtitle: "Regional database connection acceleration",
                        badgeText: String(localized: "Free tier")
                    )
                }
                .disabled(!isAccountReady)
            }

            // MARK: - AI Platform

            Section("AI & Machine Learning") {
                NavigationLink {
                    WorkersAIView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.workersAI.symbol,
                        title: "Workers AI",
                        subtitle: "Serverless LLM & vision model inference"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    AIGatewayView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.aiGateway.symbol,
                        title: "AI Gateway",
                        subtitle: "Observability, rate limiting & caching"
                    )
                }
                .disabled(!isAccountReady)
            }

            // MARK: - Zero Trust & Security

            Section("Zero Trust & Security") {
                NavigationLink {
                    TunnelsListView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.tunnels.symbol,
                        title: "Cloudflare Tunnels",
                        subtitle: "Secure internal server ingress"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    AccessAppsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.access.symbol,
                        title: "Access Applications",
                        subtitle: "Zero Trust identity & security policies"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    GatewayRulesView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.gatewayRules.symbol,
                        title: "Gateway Rules",
                        subtitle: "DNS, HTTP & Network firewall policies"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.accessGroups(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.accessGroups.symbol,
                        title: "Access Groups",
                        subtitle: "Reusable Zero Trust rule groups"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.identityProviders(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.identityProviders.symbol,
                        title: "Identity Providers",
                        subtitle: "Login methods for Access applications"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.gatewayLists(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.gatewayLists.symbol,
                        title: "Gateway Lists",
                        subtitle: "Domain, IP and email lists for Gateway policies"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.tunnelRoutes(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.tunnelRoutes.symbol,
                        title: "Tunnel Private Routes",
                        subtitle: "Private network CIDR routes via tunnels"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.virtualNetworks(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.networkSettings.symbol,
                        title: "Virtual Networks",
                        subtitle: "Isolated private networks for tunnel routes"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    TurnstileWidgetsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.turnstile.symbol,
                        title: "Turnstile Captcha",
                        subtitle: "Smart bot detection without puzzles"
                    )
                }
                .disabled(!isAccountReady)
            }

            // MARK: - Rules & Notifications

            Section("Rules & Notifications") {
                NavigationLink {
                    ResourceListView(spec: AccountResourceSpecs.logpushJobs(accountId: accountId))
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.logpush.symbol,
                        title: "Logpush",
                        subtitle: "Push account logs to storage (usage-based billing)"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    BulkRedirectListsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.bulkRedirects.symbol,
                        title: "Bulk Redirects",
                        subtitle: "High-volume URL redirects at account level"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    AlertingView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.notifications.symbol,
                        title: "Notification Alerts",
                        subtitle: "Incident policies & webhook destinations"
                    )
                }
                .disabled(!isAccountReady)
            }

            // MARK: - Account

            Section("Account") {
                NavigationLink {
                    RegistrarDomainsView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.registrar.symbol,
                        title: "Registrar",
                        subtitle: "Auto-renew, registrar lock, and WHOIS privacy"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    AccountMembersView(accountId: accountId)
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.members.symbol,
                        title: "Members",
                        subtitle: "Invite members and manage roles"
                    )
                }
                .disabled(!isAccountReady)

                NavigationLink {
                    AuditLogsView()
                } label: {
                    DeveloperHubRowView(
                        icon: AppIcon.auditLogs.symbol,
                        title: "Audit Logs",
                        subtitle: "Account change history & actor records"
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await viewModel.fetchOverview(isRefresh: true)
        }
    }
}

// MARK: - DeveloperHubRowView (Inlined & Cohesive)

struct DeveloperHubRowView: View {
    let icon: String
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    var badgeText: String?

    var body: some View {
        IconListRow(title: Text(title), subtitle: Text(subtitle), systemImage: icon) {
            if let badgeText = badgeText {
                Text(verbatim: badgeText)
                    .capsuleBadge(.neutral)
            }
        }
        // Stable, language-independent handle for UI tests.
        .accessibilityIdentifier("hub-\(icon)")
    }
}
