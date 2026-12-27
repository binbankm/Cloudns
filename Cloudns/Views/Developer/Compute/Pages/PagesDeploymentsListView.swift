import SwiftUI

// MARK: - PagesDeploymentsListView

// Apple HIG Compliant Cloudflare Pages Deployment Timeline & Pipeline History

struct PagesDeploymentsListView: View {
    let accountId: String
    let projectName: String
    @ObservedObject var viewModel: PagesProjectDetailViewModel

    @State private var selectedEnvFilter = "all" // "all" | "production" | "preview"
    @State private var searchText = ""
    @State private var selectedDeployment: PagesDeployment?
    /// Footer indent follows the scaled icon column (capped like ListRowIcon),
    /// so it stays under the row title at large Dynamic Type sizes.
    @ScaledMetric(relativeTo: .body) private var scaledIconColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth
    private var footerIndent: CGFloat {
        min(max(scaledIconColumn, DesignTokens.Icon.Spec.listRow.columnWidth),
            DesignTokens.Icon.Spec.listRow.columnWidth * 1.5) + DesignTokens.Spacing.iconText
    }

    private var productionDeployments: [PagesDeployment] {
        viewModel.deployments.filter { ($0.environment ?? "").lowercased() == "production" }
    }

    private var previewDeployments: [PagesDeployment] {
        // Unknown environment is not Preview; rows already label it Unknown.
        viewModel.deployments.filter { ($0.environment ?? "").lowercased() == "preview" }
    }

    private var filteredDeployments: [PagesDeployment] {
        var list = viewModel.deployments
        if selectedEnvFilter == "production" {
            list = productionDeployments
        } else if selectedEnvFilter == "preview" {
            list = previewDeployments
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            return list
        }
        return list.filter { dep in
            (dep.environment ?? "").localizedStandardContains(query) ||
                (dep.latestStage?.status ?? "").localizedStandardContains(query) ||
                (dep.deploymentTrigger?.metadata?.commitMessage ?? "").localizedStandardContains(query) ||
                (dep.deploymentTrigger?.metadata?.branch ?? "").localizedStandardContains(query) ||
                (dep.deploymentTrigger?.metadata?.commitHash ?? "").localizedStandardContains(query) ||
                (dep.id).localizedStandardContains(query)
        }
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // Environment Filter Bar
            Picker("Environment", selection: $selectedEnvFilter) {
                Text("All (\(viewModel.deployments.count))").tag("all")
                Text("Production (\(productionDeployments.count))").tag("production")
                Text("Preview (\(previewDeployments.count))").tag("preview")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.page)
            .onChange(of: selectedEnvFilter) { _ in
                HapticManager.selection()
            }

            UnifiedCardPage(onRefresh: { await viewModel.fetchProjectDetails() }) {
                if filteredDeployments.isEmpty && !viewModel.deployments.isEmpty && searchText.isEmpty {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            InlineEmptyRow(selectedEnvFilter == "production"
                                ? "No production deployments yet."
                                : "No preview deployments yet.")
                            Button("Clear Filter") {
                                selectedEnvFilter = "all"
                                HapticManager.selection()
                            }
                            .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                        }
                        .unifiedCardRow()
                    }
                }
                if !filteredDeployments.isEmpty {
                    UnifiedCardSection(title: Text("Deployments (\(filteredDeployments.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(filteredDeployments.enumerated()), id: \.element.id) { index, dep in
                                Button {
                                    HapticManager.impact(.light)
                                    selectedDeployment = dep
                                } label: {
                                    deploymentRow(dep).unifiedCardRow()
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.primary)
                                .contextMenu {
                                    if let urlStr = dep.url, let url = URL(string: urlStr) {
                                        Link(destination: url) {
                                            Label("Open Preview in Safari", systemImage: AppSymbol.openInSafari)
                                        }

                                        Button {
                                            copyToClipboard(urlStr, toast: "Preview URL Copied")
                                        } label: {
                                            Label("Copy Preview URL", systemImage: AppSymbol.copy)
                                        }
                                    }

                                    if let hash = dep.deploymentTrigger?.metadata?.commitHash {
                                        Button {
                                            copyToClipboard(hash, toast: "Commit Hash Copied")
                                        } label: {
                                            Label("Copy Commit Hash", systemImage: AppSymbol.copy)
                                        }
                                    }

                                    Button {
                                        copyToClipboard(dep.id, toast: "Deployment ID Copied")
                                    } label: {
                                        Label("Copy Deployment ID", systemImage: AppSymbol.copy)
                                    }
                                }
                                .accessibilityAction(named: Text("Copy Deployment ID")) {
                                    copyToClipboard(dep.id, toast: "Deployment ID Copied")
                                }
                                if index < filteredDeployments.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }
            }
            .listState(
                isLoading: !viewModel.hasFetchedData,
                loadingMessage: "Loading Deployments…",
                isEmpty: viewModel.hasFetchedData && viewModel.deployments.isEmpty,
                emptyTitle: "No Deployments",
                emptySystemImage: AppSymbol.history,
                emptyDescription: "No deployment history found for Pages project '\(projectName)'.",
                emptyActionTitle: "Refresh",
                emptyAction: { Task { await viewModel.fetchProjectDetails() } },
                isSearchEmpty: viewModel.hasFetchedData && filteredDeployments.isEmpty
                    && !searchText.isEmpty,
                searchQuery: searchText,
                searchEmptyActionTitle: "Clear Filter",
                searchEmptyAction: {
                    searchText = ""
                    selectedEnvFilter = "all"
                },
                errorMessage: (viewModel.hasFetchedData && viewModel.deployments.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
                retryAction: { Task { await viewModel.fetchProjectDetails() } }
            )
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search by Commit, Branch, or ID"
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchProjectDetails()
            }
        }
        .navigationTitle("Deployments History")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedDeployment) { dep in
            NavigationStack {
                PagesDeploymentDetailView(
                    accountId: accountId,
                    projectName: projectName,
                    deployment: dep,
                    parentViewModel: viewModel
                )
            }
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Deployment Row View

    @ViewBuilder
    private func deploymentRow(_ dep: PagesDeployment) -> some View {
        let environment = dep.environment?.lowercased()
        let isProd = environment == "production"
        // No stage status returned: unknown, never guessed as success.
        let status = dep.latestStage?.status?.lowercased()
        let isSuccess = status == "success"
        let isFailure = status == "failure" || status == "error" || status == "failed"
        let isInactive = status == "canceled" || status == "cancelled" || status == "skipped"

        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            HStack(spacing: DesignTokens.Spacing.md) {
                IconListRow(
                    title: deploymentTitle(dep),
                    systemImage: AppSymbol.history,
                    tone: isSuccess ? .success : (isFailure ? .error : (status == nil || isInactive ? .inactive : .warning))
                ) {
                    if let status {
                        CapsuleBadge(
                            text: Text(
                                isSuccess
                                    ? LocalizedStringKey("Success")
                                    : (isFailure
                                        ? LocalizedStringKey("Failed")
                                        : LocalizedStringKey(
                                            APIValueLabel.key(for: status) ?? APIValueLabel.fallback(status)
                                        ))
                            ),
                            tone: isSuccess ? .success : (isFailure ? .error : (isInactive ? .neutral : .warning)),
                            systemImage: isSuccess ? AppSymbol.success : (isFailure ? AppSymbol.error : (isInactive ? AppSymbol.pause : AppSymbol.sync))
                        )
                    }

                    // Environment badge only when the filter is not already
                    // naming it; unknown environment gets no badge.
                    if selectedEnvFilter == "all", environment == "production" || environment == "preview" {
                        Text(isProd ? LocalizedStringKey("Production") : LocalizedStringKey("Preview"))
                            .capsuleBadge(isProd ? .accent : .neutral)
                    }
                }
                RowChevron()
            }

            // Footer: timestamp, branch, commit and preview host on one caption line;
            // the status/environment badges above stay the only chips in the row.
            HStack(spacing: DesignTokens.Spacing.md) {
                if let created = dep.createdOn, let date = DateFormatters.parseISO8601(created) {
                    Text(verbatim: date.relativeFormatted())
                }
                if let branch = dep.deploymentTrigger?.metadata?.branch, !branch.isEmpty {
                    Text(verbatim: branch)
                        .lineLimit(1)
                }
                if let hash = dep.deploymentTrigger?.metadata?.commitHash, !hash.isEmpty {
                    Text(verbatim: String(hash.prefix(7)))
                        .monospacedDigit()
                }
                Spacer(minLength: DesignTokens.Spacing.md)
                if let urlStr = dep.url, !urlStr.isEmpty {
                    Text(verbatim: urlStr.replacingOccurrences(of: "https://", with: ""))
                        .font(DesignTokens.Typography.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(-1)
                }
            }
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, footerIndent)
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .contentShape(Rectangle())
    }

    private func deploymentTitle(_ dep: PagesDeployment) -> Text {
        if let msg = dep.deploymentTrigger?.metadata?.commitMessage, !msg.isEmpty {
            return Text(verbatim: msg)
        }
        return Text("Direct Deployment via Cloudflare Pages")
    }
}
