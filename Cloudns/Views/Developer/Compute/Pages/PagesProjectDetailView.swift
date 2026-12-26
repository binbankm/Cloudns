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
            .navigationTitle(project.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let sub = project.subdomain, let url = URL(string: "https://\(sub)") {
                            Link(destination: url) {
                                Label("Open Project URL", systemImage: AppSymbol.openInSafari)
                            }
                        }

                        // Build Configuration / Custom Domains live in Management
                        // below; repeating them here was a duplicate entry point.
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
            .refreshable {
                await viewModel.fetchProjectDetails()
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
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.pages,
                    title: project.name,
                    badges: headerBadges
                )
                .cardListRow()
            }

            if let sub = project.subdomain, let url = URL(string: "https://\(sub)") {
                Section(header: Text("Production URL")) {
                    ToolCopyValueRow(
                        value: "https://\(sub)", systemImage: AppSymbol.domain,
                        toast: "Production URL Copied"
                    )
                    FeatureExternalLinkRow(title: "Open Project URL", icon: AppSymbol.externalLink, url: url)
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

            if project.source?.config?.repoName != nil || project.createdOn != nil {
                Section(header: Text("Project Details")) {
                    if let repo = project.source?.config?.repoName {
                        LabeledValueRow(title: "Repository", value: repo, isTechnical: true)
                    }

                    if let created = project.createdOn {
                        LabeledValueRow(title: "Created Date", value: String(created.prefix(10)))
                    }
                }
            }

            // MARK: - Features Navigation

            Section(header: Text("Management")) {
                FeatureLinkRow(title: "Analytics & Metrics", icon: AppSymbol.traffic) {
                    PagesAnalyticsView(accountId: accountId, projectName: project.name)
                }

                FeatureLinkRow(
                    title: "Deployments History", icon: AppSymbol.history,
                    value: viewModel.deployments.isEmpty ? nil : Text("\(viewModel.deployments.count)")
                ) {
                    PagesDeploymentsListView(accountId: accountId, projectName: project.name, viewModel: viewModel)
                }

                FeatureLinkRow(
                    title: "Custom Domains", icon: AppSymbol.domain,
                    value: viewModel.domains.isEmpty ? nil : Text("\(viewModel.domains.count)")
                ) {
                    PagesDomainsView(accountId: accountId, projectName: project.name, viewModel: viewModel)
                }

                FeatureLinkRow(title: "Variables & Secrets", icon: AppSymbol.key) {
                    PagesVariablesView(accountId: accountId, project: project)
                }

                FeatureLinkRow(title: "Resource Bindings", icon: AppSymbol.attach) {
                    PagesBindingsView(accountId: accountId, project: project)
                }

                FeatureButtonRow(
                    title: "Build Configuration", icon: AppSymbol.dnsSettings,
                    trailing: { RowChevron() }
                ) {
                    showingBuildConfigSheet = true
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}
