import SwiftUI

// MARK: - WorkersListView (Pure List - No Tags)

// Apple HIG Compliant Cloudflare Workers Overview

struct WorkersListView: View {
    let accountId: String
    @StateObject private var viewModel: WorkersViewModel
    @State private var showingCreateWorkerSheet = false
    @State private var workerToDelete: WorkerScript?
    @State private var showingDeleteWorkerAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: WorkersViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchData() }) {
            if viewModel.hasFetchedData, !viewModel.workers.isEmpty, let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if !viewModel.filteredWorkers.isEmpty {
                FeatureHintSection(summary: "Serverless edge functions & microservices")
                UnifiedCardSection(title: Text("Workers Scripts (\(viewModel.filteredWorkers.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.filteredWorkers.enumerated()), id: \.element.id) { index, worker in
                            NavigationLink {
                                WorkerDetailView(accountId: accountId, worker: worker)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    WorkerRowView(worker: worker)
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(worker.id, toast: "Worker Name Copied")
                                } label: {
                                    Label("Copy Name", systemImage: AppSymbol.copy)
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    workerToDelete = worker
                                    showingDeleteWorkerAlert = true
                                } label: {
                                    Label("Delete Worker", systemImage: AppSymbol.delete)
                                }
                            }
                            .accessibilityAction(named: Text("Delete Worker")) {
                                HapticManager.impact(.medium)
                                workerToDelete = worker
                                showingDeleteWorkerAlert = true
                            }
                            if index < viewModel.filteredWorkers.count - 1 {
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
            loadingMessage: "Loading Workers…",
            isEmpty: viewModel.hasFetchedData && viewModel.workers.isEmpty,
            emptyTitle: "No Workers Found",
            emptySystemImage: AppSymbol.workers,
            emptyDescription: "You haven't deployed any Cloudflare Workers scripts to this account yet.",
            emptyActionTitle: "Create Worker",
            emptyAction: { showingCreateWorkerSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.workers.isEmpty && viewModel.filteredWorkers.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.workers.isEmpty && viewModel.searchText.isEmpty)
                ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Workers"
        )
        .navigationTitle("Workers")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateWorkerSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create Worker")
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingCreateWorkerSheet) {
            WorkerCreateSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Worker", isPresented: $showingDeleteWorkerAlert, titleVisibility: .visible, presenting: workerToDelete) { worker in
            Button("Delete '\(worker.id)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteWorker(name: worker.id) }) {
                        ToastManager.shared.showSuccess("Worker Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { worker in
            Text("Are you sure you want to permanently delete Worker '\(worker.id)'? Associated routes and scripts will be removed.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }
}

// MARK: - WorkerRowView (Inlined & Cohesive)

struct WorkerRowView: View {
    let worker: WorkerScript

    var body: some View {
        // No status badge: the scripts list returns no enabled/active state,
        // so claiming "Active" for every script would be a guess.
        IconListRow(
            title: Text(verbatim: worker.id),
            subtitle: modifiedText,
            systemImage: AppSymbol.workers
        )
    }

    private var modifiedText: Text? {
        guard let modified = worker.modifiedOn, let date = DateFormatters.parseISO8601(modified) else { return nil }
        return Text("Updated \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - WorkerCreateSheetView (Inlined & Cohesive)

struct WorkerCreateSheetView: View {
    @ObservedObject var viewModel: WorkersViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: name) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Worker names are lowercase letters, numbers, hyphens and underscores.
    private var isValidName: Bool {
        trimmedName.range(of: "^[a-z0-9]([a-z0-9_-]*[a-z0-9])?$", options: .regularExpression) != nil
    }

    private let templateCode = """
    export default {
      async fetch(request, env, ctx) {
        return new Response("Hello World from Cloudflare Workers!");
      }
    };
    """

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Worker Script Name", text: $name,
                            prompt: "my-worker", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    if !trimmedName.isEmpty && !isValidName {
                        Text("Unique script identifier (e.g. auth-middleware).")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: "Unique script identifier (e.g. auth-middleware).")
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("New Worker")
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
                                try await viewModel.createWorker(name: trimmedName, code: templateCode)
                                ToastManager.shared.showSuccess("Worker Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(!isValidName || isCreating)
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
