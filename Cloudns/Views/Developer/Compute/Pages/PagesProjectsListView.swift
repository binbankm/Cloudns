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
        UnifiedCardPage(onRefresh: { await viewModel.fetchData() }) {
            if viewModel.hasFetchedData, !viewModel.pages.isEmpty, let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if !viewModel.filteredPages.isEmpty {
                UnifiedCardSection(title: Text("Pages Projects (\(viewModel.filteredPages.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.filteredPages.enumerated()), id: \.element.id) { index, page in
                            NavigationLink {
                                PagesProjectDetailView(accountId: accountId, project: page)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    pagesRow(page)
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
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
                            .accessibilityAction(named: Text("Delete Project")) {
                                HapticManager.impact(.medium)
                                pagesProjectToDelete = page
                                showingDeletePagesAlert = true
                            }
                            if index < viewModel.filteredPages.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Pages Projects…",
            isEmpty: viewModel.hasFetchedData && viewModel.pages.isEmpty,
            emptyTitle: "No Pages Projects Found",
            emptySystemImage: AppSymbol.pages,
            emptyDescription: "You haven't connected or deployed any Cloudflare Pages projects yet.",
            emptyActionTitle: "Create Pages Project",
            emptyAction: { showingCreatePagesSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.pages.isEmpty && viewModel.filteredPages.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.pages.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
        .expandableSearch(
            text: $viewModel.searchText,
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
                .sheetPageBackground()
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: name), String(describing: branch)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var branch = "main"
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedBranch: String {
        branch.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pages project names are lowercase letters, numbers and hyphens.
    private var isDuplicate: Bool { viewModel.pages.contains { $0.name == trimmedName } }
    private var isValidName: Bool {
        trimmedName.range(of: "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", options: .regularExpression) != nil
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Project Name", text: $name,
                            prompt: "my-pages-site", keyboard: .asciiCapable, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Production Branch", text: $branch,
                            prompt: "main", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    if isDuplicate {
                        Text("A project with this name already exists.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else if !trimmedName.isEmpty && !isValidName {
                        Text("Unique project name across your account.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: "Unique project name across your account.")
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("New Pages Project")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard !isCreating else { return }
                        isCreating = true
                        errorMessage = nil
                        Task {
                            do {
                                try await viewModel.createPagesProject(
                                    name: trimmedName,
                                    branch: trimmedBranch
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
                    .disabled(!isValidName || trimmedBranch.isEmpty || trimmedBranch.contains(where: { $0.isWhitespace }) || isDuplicate || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isCreating)
        }
    }
}
