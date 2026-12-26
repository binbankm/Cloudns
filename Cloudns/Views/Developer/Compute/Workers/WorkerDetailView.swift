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
            .navigationTitle(worker.id)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.fetchDetails()
            }
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchDetails()
                }
            }
            .onAppear {
                WidgetDataStore.shared.syncWorkerWithAnalytics(script: worker, accountId: accountId)
            }
    }

    private var headerBadges: [HeaderBadge] {
        var badges: [HeaderBadge] = []
        if let usageModel = viewModel.worker.usageModel, !usageModel.isEmpty {
            badges.append(HeaderBadge(verbatim: usageModel.capitalized, style: .accent))
        } else {
            // Usage model not returned: unknown, never guessed as Standard.
            badges.append(HeaderBadge("Unknown", style: .neutral))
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
        if let sub = viewModel.subdomain {
            badges.append(
                sub.enabled
                    ? HeaderBadge("workers.dev", style: .status(.success))
                    : HeaderBadge("subdomain off", style: .status(.inactive))
            )
        }
        return badges
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.workers,
                    title: viewModel.worker.id,
                    badges: headerBadges
                )
                .cardListRow()
            }

            if let sub = viewModel.subdomain {
                Section {
                    FeatureToggleRow(
                        title: "Enable workers.dev Subdomain", icon: AppSymbol.link, settingId: nil,
                        isOn: sub.enabled, isReady: !viewModel.isSubdomainUpdating
                    ) { val in
                        Task { await viewModel.toggleSubdomain(enabled: val) }
                    }
                    // Only the real URL, when known. The toggle + header badge already
                    // say enabled/disabled; a second "Enabled" row repeated them.
                    if let url = viewModel.workersDevURL {
                        ToolCopyValueRow(value: url, toast: "Subdomain URL Copied")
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

            if !viewModel.scriptContent.isEmpty || viewModel.worker.compatibilityDate != nil
                || viewModel.worker.modifiedOn != nil {
                Section(header: Text("Script Details")) {
                    if !viewModel.scriptContent.isEmpty {
                        LabeledValueRow(
                            title: "Total Size",
                            value: ByteCountFormatters.format(viewModel.scriptContent.utf8.count),
                            isTechnical: true
                        )
                    }

                    if let compat = viewModel.worker.compatibilityDate {
                        LabeledValueRow(title: "Compatibility Date", value: compat, isTechnical: true)
                    }

                    if let modified = viewModel.worker.modifiedOn,
                       let date = DateFormatters.parseISO8601(modified) {
                        LabeledValueRow(
                            title: "Last Modified",
                            value: date.displayFormatted(date: .abbreviated, time: .shortened)
                        )
                    }
                }
            }

            // MARK: - Management Links

            Section(header: Text("Management")) {
                FeatureLinkRow(title: "Analytics & Metrics", icon: AppSymbol.traffic) {
                    WorkerAnalyticsView(accountId: accountId, scriptName: worker.id)
                }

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

                FeatureLinkRow(title: "Deployments History", icon: AppSymbol.history) {
                    WorkerDeploymentsView(accountId: accountId, scriptName: worker.id)
                }

                FeatureLinkRow(
                    title: "Domains & Routes", icon: AppSymbol.domain,
                    value: (viewModel.worker.routes?.isEmpty ?? true) ? nil : Text("\(viewModel.worker.routes?.count ?? 0)")
                ) {
                    WorkerRoutesView(accountId: accountId, scriptName: worker.id, fallbackRoutes: viewModel.worker.routes ?? [])
                }

                FeatureLinkRow(title: "Variables & Secrets", icon: AppSymbol.key) {
                    WorkerSecretsView(accountId: accountId, scriptName: worker.id)
                }

                FeatureLinkRow(
                    title: "Resource Bindings", icon: AppSymbol.attach,
                    value: viewModel.bindings.isEmpty ? nil : Text("\(viewModel.bindings.count)")
                ) {
                    WorkerBindingsView(accountId: accountId, scriptName: worker.id, bindings: viewModel.bindings)
                }

                FeatureLinkRow(
                    title: "Cron Triggers", icon: AppSymbol.clock,
                    value: viewModel.schedules.isEmpty ? nil : Text("\(viewModel.schedules.count)")
                ) {
                    WorkerTriggersView(accountId: accountId, scriptName: worker.id)
                }

                FeatureLinkRow(title: "Real-Time Logs", icon: AppSymbol.terminal) {
                    WorkerTailView(accountId: accountId, scriptName: worker.id)
                }
            }

            // MARK: - Debugging

            Section(header: Text("Debugging")) {
                FeatureLinkRow(title: "Test Dispatch", icon: AppSymbol.run) {
                    WorkerTestView(
                        scriptName: worker.id, initialRoute: viewModel.worker.routes?.first,
                        workersDevURL: viewModel.workersDevURL
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}
