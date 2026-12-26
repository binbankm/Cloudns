import SwiftUI

// MARK: - PagesProjectsListView (Pure List - No Tags)

// Apple HIG Compliant Cloudflare Pages Overview

struct PagesProjectsListView: View {
    let accountId: String
    @StateObject private var viewModel: WorkersViewModel
    @State private var showingCreatePagesSheet = false
    @State private var pagesProjectToDelete: PagesProject?
    @State private var showingDeletePagesAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: WorkersViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "Static site hosting & full-stack web apps")
            if !viewModel.filteredPages.isEmpty {
                Section(header: Text("Pages Projects (\(viewModel.filteredPages.count))")) {
                    ForEach(viewModel.filteredPages) { page in
                        NavigationLink {
                            PagesProjectDetailView(accountId: accountId, project: page)
                        } label: {
                            pagesRow(page)
                        }
                        .contextMenu {
                            if let sub = page.subdomain {
                                Button {
                                    copyToClipboard(sub, toast: "Subdomain Copied")
                                } label: {
                                    Label("Copy Subdomain", systemImage: AppSymbol.copy)
                                }
                            }

                            Button {
                                copyToClipboard(page.name, toast: "Project Name Copied")
                            } label: {
                                Label("Copy Project Name", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                pagesProjectToDelete = page
                                showingDeletePagesAlert = true
                            } label: {
                                Label("Delete Project", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                pagesProjectToDelete = page
                                showingDeletePagesAlert = true
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Pages Projects…",
            isEmpty: viewModel.hasFetchedData && viewModel.pages.isEmpty,
            emptyTitle: "No Pages Projects Found",
            emptySystemImage: AppSymbol.pages,
            emptyDescription: "You haven't connected or deployed any Cloudflare Pages projects yet.",
            emptyActionTitle: "Create Pages Project",
            emptyAction: { showingCreatePagesSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && viewModel.filteredPages.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.pages.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Pages Projects"
        )
        .navigationTitle("Pages")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreatePagesSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create Pages Project")
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingCreatePagesSheet) {
            PagesCreateProjectSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Pages Project", isPresented: $showingDeletePagesAlert,
            titleVisibility: .visible, presenting: pagesProjectToDelete
        ) { proj in
            Button("Delete '\(proj.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deletePagesProject(name: proj.name) }) {
                        ToastManager.shared.showSuccess("Pages Project Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { proj in
            Text("Are you sure you want to delete Pages project '\(proj.name)'? Deployments and hosted assets will be permanently removed.")
        }
        .refreshable { await viewModel.fetchData() }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }

    @ViewBuilder
    private func pagesRow(_ page: PagesProject) -> some View {
        IconListRow(
            title: Text(verbatim: page.name),
            subtitle: page.subdomain.map { Text(verbatim: $0) },
            systemImage: AppSymbol.pages
        ) {
            if let branch = page.productionBranch {
                CapsuleBadge(verbatim: branch, tone: .accent, systemImage: AppSymbol.routing)
            }
        }
    }
}

// MARK: - PagesCreateProjectSheetView (Inlined & Cohesive)

struct PagesCreateProjectSheetView: View {
    @ObservedObject var viewModel: WorkersViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var branch = "main"
    @State private var isCreating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Project Name", text: $name,
                        prompt: "my-pages-site", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Unique project name across your account.")
                }

                Section {
                    LabeledFormField(
                        title: "Production Branch", text: $branch,
                        prompt: "main", keyboard: .asciiCapable, isTechnical: true
                    )
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Pages Project")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await viewModel.createPagesProject(
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    branch: branch.trimmingCharacters(in: .whitespaces)
                                )
                                ToastManager.shared.showSuccess("Pages Project Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
