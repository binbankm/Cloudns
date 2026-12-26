import SwiftUI

// MARK: - PagesDeploymentsListView

// Apple HIG Compliant Cloudflare Pages Deployment Timeline & Pipeline History

struct PagesDeploymentsListView: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    let projectName: String
    @ObservedObject var viewModel: PagesProjectDetailViewModel

    @State private var selectedEnvFilter = "all" // "all" | "production" | "preview"
    @State private var searchText = ""
    @State private var selectedDeployment: PagesDeployment?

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

        if searchText.isEmpty {
            return list
        }
        return list.filter { dep in
            (dep.environment ?? "").localizedStandardContains(searchText) ||
                (dep.latestStage?.status ?? "").localizedStandardContains(searchText) ||
                (dep.deploymentTrigger?.metadata?.commitMessage ?? "").localizedStandardContains(searchText) ||
                (dep.deploymentTrigger?.metadata?.branch ?? "").localizedStandardContains(searchText) ||
                (dep.deploymentTrigger?.metadata?.commitHash ?? "").localizedStandardContains(searchText) ||
                (dep.id).localizedStandardContains(searchText)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Environment Filter Bar
            Picker("Environment", selection: $selectedEnvFilter) {
                Text("All (\(viewModel.deployments.count))").tag("all")
                Text("Production (\(productionDeployments.count))").tag("production")
                Text("Preview (\(previewDeployments.count))").tag("preview")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGroupedBackground))
            .onChange(of: selectedEnvFilter) { _ in
                HapticManager.selection()
            }

            List {
                if !filteredDeployments.isEmpty {
                    Section(
                        header: Text("Deployments (\(filteredDeployments.count))"),
                        footer: FeatureFooter(text: "Tap any deployment to inspect the full build pipeline, stage durations, and console logs.")
                    ) {
                        ForEach(filteredDeployments) { dep in
                            Button {
                                HapticManager.impact(.light)
                                selectedDeployment = dep
                            } label: {
                                deploymentRow(dep)
                            }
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if let urlStr = dep.url, let url = URL(string: urlStr) {
                                    Link(destination: url) {
                                        Label("Preview", systemImage: AppSymbol.openInSafari)
                                    }
                                    .tint(themeAccent)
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
            .listState(
                isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
                loadingMessage: "Loading Deployments…",
                isEmpty: viewModel.hasFetchedData && viewModel.deployments.isEmpty,
                emptyTitle: "No Deployments",
                emptySystemImage: AppSymbol.history,
                emptyDescription: "No deployment history found for Pages project '\(projectName)'.",
                isSearchEmpty: viewModel.hasFetchedData && filteredDeployments.isEmpty
                    && (!searchText.isEmpty || selectedEnvFilter != "all"),
                searchQuery: searchText.isEmpty ? String(localized: "Preview") : searchText,
                errorMessage: (viewModel.hasFetchedData && viewModel.deployments.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
                retryAction: { Task { await viewModel.fetchProjectDetails() } }
            )
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search by Commit, Branch, or ID"
        )
        .navigationTitle("Deployments History")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.fetchProjectDetails()
        }
        .sheet(item: $selectedDeployment) { dep in
            NavigationStack {
                PagesDeploymentDetailView(
                    accountId: accountId,
                    projectName: projectName,
                    deployment: dep,
                    parentViewModel: viewModel
                )
            }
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
        let isFailure = status == "failure" || status == "error"

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                IconListRow(
                    title: deploymentTitle(dep),
                    systemImage: AppSymbol.history,
                    tone: isSuccess ? .success : (isFailure ? .error : (status == nil ? .inactive : .warning))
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
                            tone: isSuccess ? .success : (isFailure ? .error : .warning),
                            systemImage: isSuccess ? AppSymbol.success : (isFailure ? AppSymbol.error : AppSymbol.sync)
                        )
                    } else {
                        Text("Unknown").capsuleBadge(.neutral)
                    }

                    if environment == nil {
                        Text("Unknown").capsuleBadge(.neutral)
                    } else {
                        Text(isProd ? LocalizedStringKey("Production") : LocalizedStringKey("Preview"))
                            .capsuleBadge(isProd ? .accent : .neutral)
                    }
                }
                RowChevron()
            }

            // Footer: Timestamp + Branch + Commit Hash + Preview URL indicator
            HStack(spacing: 8) {
                if let created = dep.createdOn, let date = DateFormatters.parseISO8601(created) {
                    HStack(spacing: 4) {
                        Image(systemName: AppSymbol.clock)
                            .font(.caption2)
                        Text(verbatim: date.relativeFormatted())
                            .font(.caption)
                    }
                    .foregroundStyle(.secondary)
                }

                if let branch = dep.deploymentTrigger?.metadata?.branch, !branch.isEmpty {
                    CapsuleBadge(verbatim: branch, tone: .neutral, systemImage: AppSymbol.routing)
                }

                if let hash = dep.deploymentTrigger?.metadata?.commitHash, !hash.isEmpty {
                    Text(verbatim: String(hash.prefix(7)))
                        .monospacedDigit()
                        .capsuleBadge(.neutral)
                }

                Spacer()

                if let urlStr = dep.url, !urlStr.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: AppSymbol.domain)
                            .font(.caption2)
                        Text(verbatim: urlStr.replacingOccurrences(of: "https://", with: ""))
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private func deploymentTitle(_ dep: PagesDeployment) -> Text {
        if let msg = dep.deploymentTrigger?.metadata?.commitMessage, !msg.isEmpty {
            return Text(verbatim: msg)
        }
        return Text("Direct Deployment via Cloudflare Pages")
    }
}
