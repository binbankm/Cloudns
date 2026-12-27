import SwiftUI

// MARK: - PagesProjectDetailView

// Apple HIG Compliant Cloudflare Pages Project Hub & Top-level Management

struct PagesProjectDetailView: View {
    let accountId: String
    /// Snapshot from the list; the view model replaces it with a fresh fetch.
    private var project: PagesProject { viewModel.project }
    @StateObject private var viewModel: PagesProjectDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showingDeleteAlert = false
    @State private var showingBuildConfigSheet = false

    init(accountId: String, project: PagesProject) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: PagesProjectDetailViewModel(accountId: accountId, project: project))
    }

    var body: some View {
        contentView
            .navigationTitle("Pages Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Build Configuration / Custom Domains / Open URL live
                        // in the list below; repeating them here was duplication.
                        Button(role: .destructive) {
                            HapticManager.impact(.medium)
                            showingDeleteAlert = true
                        } label: {
                            Label("Delete Project", systemImage: AppSymbol.delete)
                        }
                    } label: {
                        Image(systemName: AppSymbol.more)
                    }
                    .accessibilityLabel("More Actions")
                }
            }
            .confirmationDialog("Delete Pages Project", isPresented: $showingDeleteAlert, titleVisibility: .visible) {
                Button("Delete '\(project.name)'", role: .destructive) {
                    Task {
                        do {
                            try await PagesService.shared.deletePagesProject(accountId: accountId, projectName: project.name)
                            ToastManager.shared.showSuccess("Pages Project Deleted")
                            HapticManager.notification(.success)
                            dismiss()
                        } catch {
                            ToastManager.shared.showError("Failed to Delete Pages Project")
                            HapticManager.notification(.error)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    """
                    Are you sure you want to delete Pages project '\(project.name)'? \
                    Deployments and hosted assets will be permanently removed.
                    """
                )
            }
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchProjectDetails()
                }
            }
            .onAppear {
                WidgetDataStore.shared.syncPagesWithAnalytics(project: project, accountId: accountId)
            }
            .sheet(isPresented: $showingBuildConfigSheet) {
                PagesBuildConfigEditorView(accountId: accountId, project: project, parentViewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
            }
    }

    private var headerBadges: [HeaderBadge] {
        var badges: [HeaderBadge] = []
        if let branch = project.productionBranch {
            // A branch name is not a health state; accent, not success green.
            badges.append(HeaderBadge(verbatim: branch, style: .accent))
        }
        return badges
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchProjectDetails() }) {
            ResourceHeaderCard(
                systemImage: AppSymbol.pages,
                title: project.name,
                badges: headerBadges
            )

            if let sub = project.subdomain, let url = URL(string: "https://\(sub)") {
                UnifiedCardSection(title: "Production URL") {
                    UnifiedCardGroup {
                        ToolCopyValueRow(
                            value: "https://\(sub)", systemImage: AppSymbol.domain,
                            toast: "Production URL Copied"
                        )
                        .unifiedCardRow()
                        UnifiedCardDivider()
                        FeatureExternalLinkRow(title: "Open Project URL", icon: AppSymbol.externalLink, url: url)
                    }
                }
            }

            InlineLoadStatusSection(
                isLoading: viewModel.isLoading,
                hasFetchedData: viewModel.hasFetchedData,
                errorMessage: viewModel.errorMessage
            ) {
                Task { await viewModel.fetchProjectDetails() }
            }

            // MARK: - Project Details

            if let created = project.createdOn {
                UnifiedCardSection(title: "Details") {
                    UnifiedCardGroup {
                        LabeledValueRow(
                            title: "Created Date",
                            value: DateFormatters.parseISO8601(created)?
                                .displayFormatted(date: .abbreviated, time: .omitted) ?? String(created.prefix(10))
                        )
                    }
                }
            }

            PagesGitSourceSection(viewModel: viewModel, project: project)

            // MARK: - Features Navigation

            UnifiedCardSection(title: "Management") {
                UnifiedCardGroup {
                    FeatureLinkRow(title: "Analytics & Metrics", icon: AppSymbol.traffic) {
                        PagesAnalyticsView(accountId: accountId, projectName: project.name)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Deployments History", icon: AppSymbol.history,
                        value: viewModel.deployments.isEmpty ? nil : Text("\(viewModel.deployments.count)")
                    ) {
                        PagesDeploymentsListView(accountId: accountId, projectName: project.name, viewModel: viewModel)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(
                        title: "Custom Domains", icon: AppSymbol.domain,
                        value: viewModel.domains.isEmpty ? nil : Text("\(viewModel.domains.count)")
                    ) {
                        PagesDomainsView(accountId: accountId, projectName: project.name, viewModel: viewModel)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(title: "Variables and Secrets", icon: AppSymbol.key) {
                        PagesVariablesView(accountId: accountId, project: project)
                    }
                    UnifiedCardDivider()

                    FeatureLinkRow(title: "Resource Bindings", icon: AppSymbol.attach) {
                        PagesBindingsView(accountId: accountId, project: project)
                    }
                    UnifiedCardDivider()

                    FeatureButtonRow(
                        title: "Build Configuration", icon: AppSymbol.configuration,
                        trailing: { RowChevron() }
                    ) {
                        showingBuildConfigSheet = true
                    }
                    // The editor prefills from the project snapshot; opening it
                    // before the fresh fetch could overwrite newer settings.
                    .disabled(!viewModel.hasFetchedData || viewModel.errorMessage != nil)
                }
            }
        }
    }
}
