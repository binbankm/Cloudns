import SwiftUI

// MARK: - WorkerDeploymentsView

// Apple HIG Compliant Cloudflare Worker Deployment Timeline & Rollback Engine

struct WorkerDeploymentsView: View {
    let accountId: String
    let scriptName: String
    @StateObject private var viewModel: WorkerDeploymentsViewModel
    @State private var deploymentToRollback: WorkerDeployment?
    @State private var showingRollbackAlert = false
    /// Footer indent follows the scaled icon column (capped like ListRowIcon),
    /// so it stays under the row title at large Dynamic Type sizes.
    @ScaledMetric(relativeTo: .body) private var scaledIconColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth
    private var footerIndent: CGFloat {
        min(max(scaledIconColumn, DesignTokens.Icon.Spec.listRow.columnWidth),
            DesignTokens.Icon.Spec.listRow.columnWidth * 1.5) + DesignTokens.Spacing.iconText
    }

    init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerDeploymentsViewModel(accountId: accountId, scriptName: scriptName))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchDeployments() }) {
            if viewModel.hasFetchedData, !viewModel.deployments.isEmpty, let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if !viewModel.filteredDeployments.isEmpty {
                UnifiedCardSection(title: Text("Deployments (\(viewModel.filteredDeployments.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.filteredDeployments.enumerated()), id: \.element.id) { index, dep in
                            // Latest is a property of the full history, not of the search
                            // results: index 0 of a filtered list mislabels old deployments
                            // as Active and hides their rollback action.
                            let isLatest = dep.id == viewModel.deployments.first?.id
                            deploymentRow(dep, isLatest: isLatest)
                                .unifiedCardRow()
                                .accessibilityAction(named: Text(rollbackTitle(dep))) {
                                    if !isLatest {
                                        deploymentToRollback = dep
                                        showingRollbackAlert = true
                                    }
                                }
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
                                .accessibilityAction(named: Text("Copy Deployment ID")) {
                                    copyToClipboard(dep.id, toast: "Deployment ID Copied")
                                }
                            if index < viewModel.filteredDeployments.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Deployments"
        )
        .navigationTitle("Deployments")
        .navigationBarTitleDisplayMode(.inline)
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
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.deployments.isEmpty && viewModel.filteredDeployments.isEmpty && !viewModel.searchText.isEmpty,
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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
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

            // Footer: timestamp, author and short ID on one caption line.
            HStack(spacing: DesignTokens.Spacing.md) {
                if let created = dep.createdOn, let date = DateFormatters.parseISO8601(created) {
                    Text(verbatim: date.relativeFormatted())
                }
                if let author = dep.authorEmail ?? dep.author, !author.isEmpty {
                    Text(verbatim: author)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(-1)
                }
                Spacer(minLength: DesignTokens.Spacing.md)
                if dep.number != nil {
                    Text(verbatim: String(dep.id.prefix(7)))
                        .monospacedDigit()
                }
            }
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, footerIndent)
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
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
