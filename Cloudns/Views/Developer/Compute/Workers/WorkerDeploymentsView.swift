import SwiftUI

// MARK: - WorkerDeploymentsView

// Apple HIG Compliant Cloudflare Worker Deployment Timeline & Rollback Engine

struct WorkerDeploymentsView: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    let scriptName: String
    @StateObject private var viewModel: WorkerDeploymentsViewModel
    @State private var deploymentToRollback: WorkerDeployment?
    @State private var showingRollbackAlert = false

    init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerDeploymentsViewModel(accountId: accountId, scriptName: scriptName))
    }

    var body: some View {
        List {
            if !viewModel.filteredDeployments.isEmpty {
                Section(
                    header: Text("Deployments (\(viewModel.filteredDeployments.count))"),
                    footer: FeatureFooter(
                        text: "Roll back to any previous deployment version to instantly restore your Worker code, routes, and environment configuration."
                    )
                ) {
                    ForEach(viewModel.filteredDeployments) { dep in
                        // Latest is a property of the full history, not of the search
                        // results: index 0 of a filtered list mislabels old deployments
                        // as Active and hides their rollback action.
                        let isLatest = dep.id == viewModel.deployments.first?.id
                        deploymentRow(dep, isLatest: isLatest)
                            .contextMenu {
                                if !isLatest {
                                    Button {
                                        HapticManager.impact(.medium)
                                        deploymentToRollback = dep
                                        showingRollbackAlert = true
                                    } label: {
                                        Label(rollbackTitle(dep), systemImage: AppSymbol.rollback)
                                    }
                                }

                                Button {
                                    copyToClipboard(dep.id, toast: "Deployment ID Copied")
                                } label: {
                                    Label("Copy Deployment ID", systemImage: AppSymbol.copy)
                                }

                                if let author = dep.authorEmail ?? dep.author, !author.isEmpty {
                                    Button {
                                        copyToClipboard(author, toast: "Author Email Copied")
                                    } label: {
                                        Label("Copy Author Email", systemImage: AppSymbol.copy)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isLatest {
                                    Button {
                                        HapticManager.impact(.medium)
                                        deploymentToRollback = dep
                                        showingRollbackAlert = true
                                    } label: {
                                        Label("Rollback", systemImage: AppSymbol.rollback)
                                    }
                                    .tint(StatusTone.warning.color)
                                }

                                Button {
                                    copyToClipboard(dep.id, toast: "Deployment ID Copied")
                                } label: {
                                    Label("Copy ID", systemImage: AppSymbol.copy)
                                }
                                .tint(themeAccent)
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Deployments"
        )
        .navigationTitle("Deployments")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.fetchDeployments()
        }
        .confirmationDialog(
            "Rollback Deployment",
            isPresented: $showingRollbackAlert,
            titleVisibility: .visible,
            presenting: deploymentToRollback
        ) { dep in
            Button(rollbackTitle(dep), role: .destructive) {
                HapticManager.impact(.heavy)
                Task {
                    let success = await viewModel.rollback(deployment: dep)
                    if success {
                        if let number = dep.number {
                            ToastManager.shared.showSuccess("Rolled back to Version #\(number)")
                        } else {
                            ToastManager.shared.showSuccess("Rolled Back to Deployment")
                        }
                        HapticManager.notification(.success)
                    } else {
                        ToastManager.shared.showError("Failed to Roll Back")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { dep in
            if let number = dep.number {
                Text("Are you sure you want to rollback '\(scriptName)' to Version #\(number)? Traffic will immediately be routed to this deployment version.")
            } else {
                Text("Traffic will immediately be routed to this deployment version.")
            }
        }
        .listState(
            isLoading: viewModel.isLoading && !viewModel.hasFetchedData,
            loadingMessage: "Loading Deployments…",
            isEmpty: viewModel.hasFetchedData && viewModel.deployments.isEmpty,
            emptyTitle: "No Deployments",
            emptySystemImage: AppSymbol.history,
            emptyDescription: "No deployment history found for Worker '\(scriptName)'.",
            emptyActionTitle: "Refresh",
            emptyAction: { Task { await viewModel.fetchDeployments() } },
            isSearchEmpty: viewModel.hasFetchedData && viewModel.filteredDeployments.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.deployments.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchDeployments() } }
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchDeployments()
            }
        }
    }

    // MARK: - Row Subview

    @ViewBuilder
    private func deploymentRow(_ dep: WorkerDeployment, isLatest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            IconListRow(
                title: dep.number.map { Text(verbatim: "v\($0)") } ?? Text(verbatim: String(dep.id.prefix(7))),
                subtitle: annotationText(dep),
                systemImage: AppSymbol.history,
                isActive: isLatest
            ) {
                if isLatest {
                    Text("Active")
                        .capsuleBadge(.success)
                }
                CapsuleBadge(verbatim: dep.displaySource, tone: .neutral, systemImage: sourceIcon(for: dep.source))
            }

            // Footer: Timestamp + Author + ID
            HStack(spacing: 8) {
                if let created = dep.createdOn, let date = DateFormatters.parseISO8601(created) {
                    HStack(spacing: 4) {
                        Image(systemName: AppSymbol.clock)
                            .font(.caption2)
                        Text(date.relativeFormatted())
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                if let author = dep.authorEmail ?? dep.author, !author.isEmpty {
                    Text("•")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 4) {
                        Image(systemName: AppSymbol.person)
                            .font(.caption2)
                        Text(verbatim: author)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                }

                Spacer()

                Text(verbatim: String(dep.id.prefix(7)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
    }

    /// "Rollback to Version #n", or plain "Rollback" when the version number wasn't returned.
    private func rollbackTitle(_ dep: WorkerDeployment) -> LocalizedStringKey {
        if let number = dep.number {
            return "Rollback to Version #\(number)"
        }
        return "Rollback"
    }

    private func annotationText(_ dep: WorkerDeployment) -> Text? {
        guard let msg = dep.annotations?.message, !msg.isEmpty else { return nil }
        return Text(verbatim: msg)
    }

    private func sourceIcon(for source: String?) -> String {
        guard let s = source?.lowercased() else { return AppSymbol.dnsOnly }
        if s.contains("wrangler") { return AppSymbol.terminal }
        if s.contains("dash") { return AppSymbol.pages }
        if s.contains("git") { return AppSymbol.routing }
        if s.contains("rollback") { return AppSymbol.rollback }
        if s.contains("api") { return AppSymbol.network }
        return AppSymbol.dnsOnly
    }
}
