import SwiftUI
import UniformTypeIdentifiers

// MARK: - WorkerDetailView

// Apple HIG Compliant Cloudflare Worker Script Architecture, Subdomain & Dispatch Hub

struct WorkerDetailView: View {
    let accountId: String
    let worker: WorkerScript
    @StateObject private var viewModel: WorkerDetailViewModel

    init(accountId: String, worker: WorkerScript) {
        self.accountId = accountId
        self.worker = worker
        _viewModel = StateObject(wrappedValue: WorkerDetailViewModel(accountId: accountId, worker: worker))
    }

    var body: some View {
        contentView
            .navigationTitle("Worker")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchDetails()
                }
            }
            .onAppear {
                WidgetDataStore.shared.syncWorkerWithAnalytics(script: worker, accountId: accountId)
            }
    }

    private var resourceBindingCount: Int {
        viewModel.bindings.filter { $0.type != "plain_text" && $0.type != "secret_text" }.count
    }

    private var headerBadges: [HeaderBadge] {
        var badges: [HeaderBadge] = []
        if let usageModel = viewModel.worker.usageModel, !usageModel.isEmpty {
            badges.append(HeaderBadge(verbatim: usageModel.capitalized, style: .accent))
        }
        if !viewModel.modules.isEmpty {
            badges.append(
                HeaderBadge(
                    viewModel.modules.count > 1
                        ? LocalizedStringKey("\(viewModel.modules.count) ESM Modules")
                        : LocalizedStringKey("ESM Module"),
                    style: .accent
                )
            )
        }
        return badges
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchDetails() }) {
            ResourceHeaderCard(
                systemImage: AppSymbol.workers,
                title: viewModel.worker.id,
                badges: headerBadges
            )

            if let sub = viewModel.subdomain {
                UnifiedCardSection(title: Text(verbatim: "workers.dev")) {
                    UnifiedCardGroup {
                        FeatureToggleRow(
                            title: "Enable workers.dev Subdomain", icon: AppSymbol.link, settingId: nil,
                            isOn: sub.enabled, isReady: !viewModel.isSubdomainUpdating
                        ) { val in
                            Task { await viewModel.toggleSubdomain(enabled: val) }
                        }
                        // Only the real URL, when known. The toggle + header badge already
                        // say enabled/disabled; a second "Enabled" row repeated them.
                        if let url = viewModel.workersDevURL {
                            UnifiedCardDivider()
                            ToolCopyValueRow(value: url, toast: "Subdomain URL Copied")
                                .unifiedCardRow()
                        }
                    }
                }
            }

            InlineLoadStatusSection(
                isLoading: viewModel.isLoading,
                hasFetchedData: viewModel.hasFetchedData,
                errorMessage: viewModel.errorMessage
            ) {
                Task { await viewModel.fetchDetails() }
            }

            // MARK: - Script Details

            if viewModel.worker.compatibilityDate != nil
                || viewModel.worker.modifiedOn != nil {
                UnifiedCardSection(title: "Details") {
                    UnifiedCardGroup {
                        if let compat = viewModel.worker.compatibilityDate {
                            LabeledValueRow(title: "Compatibility Date", value: compat, isTechnical: true)
                        }

                        if let modified = viewModel.worker.modifiedOn,
                           let date = DateFormatters.parseISO8601(modified) {
                            if viewModel.worker.compatibilityDate != nil {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(
                                title: "Last Modified",
                                value: date.displayFormatted(date: .abbreviated, time: .shortened)
                            )
                        }
                    }
                }
            }

            // MARK: - Management Links

            UnifiedCardSection(title: "Management") {
                UnifiedCardGroup {
                    FeatureLinkRow(title: "Analytics & Metrics", icon: AppSymbol.traffic) {
                        WorkerAnalyticsView(accountId: accountId, scriptName: worker.id)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Source Code", icon: AppSymbol.code,
                        value: viewModel.scriptContent.isEmpty ? nil : Text(verbatim: ByteCountFormatters.format(viewModel.scriptContent.utf8.count))
                    ) {
                        WorkerSourceCodeView(
                            parentViewModel: viewModel,
                            scriptName: worker.id,
                            modules: viewModel.modules,
                            singleScriptContent: viewModel.scriptContent
                        )
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(title: "Deployments History", icon: AppSymbol.history) {
                        WorkerDeploymentsView(accountId: accountId, scriptName: worker.id)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Domains & Routes", icon: AppSymbol.domain,
                        value: (viewModel.worker.routes?.isEmpty ?? true) ? nil : Text("\(viewModel.worker.routes?.count ?? 0)")
                    ) {
                        WorkerRoutesView(accountId: accountId, scriptName: worker.id, fallbackRoutes: viewModel.worker.routes ?? [])
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(title: "Variables and Secrets", icon: AppSymbol.key) {
                        WorkerSecretsView(accountId: accountId, scriptName: worker.id)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Resource Bindings", icon: AppSymbol.attach,
                        value: resourceBindingCount == 0 ? nil : Text("\(resourceBindingCount)")
                    ) {
                        WorkerBindingsView(accountId: accountId, scriptName: worker.id, bindings: viewModel.bindings)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Cron Triggers", icon: AppSymbol.clock,
                        value: viewModel.schedules.isEmpty ? nil : Text("\(viewModel.schedules.count)")
                    ) {
                        WorkerTriggersView(accountId: accountId, scriptName: worker.id)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(title: "Real-Time Logs", icon: AppSymbol.terminal) {
                        WorkerTailView(accountId: accountId, scriptName: worker.id)
                    }
                }
            }

            // MARK: - Debugging

            UnifiedCardSection(title: "Debugging") {
                UnifiedCardGroup {
                    FeatureLinkRow(title: "Test Dispatch", icon: AppSymbol.run) {
                        WorkerTestView(
                            scriptName: worker.id, initialRoute: viewModel.worker.routes?.first,
                            workersDevURL: viewModel.workersDevURL
                        )
                    }
                }
            }
        }
    }
}
