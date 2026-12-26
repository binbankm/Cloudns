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
        List {
            FeatureHintSection(summary: "Serverless edge functions & microservices")
            if !viewModel.filteredWorkers.isEmpty {
                Section(header: Text("Workers Scripts (\(viewModel.filteredWorkers.count))")) {
                    ForEach(viewModel.filteredWorkers) { worker in
                        NavigationLink {
                            WorkerDetailView(accountId: accountId, worker: worker)
                        } label: {
                            WorkerRowView(worker: worker)
                        }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                workerToDelete = worker
                                showingDeleteWorkerAlert = true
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
            loadingMessage: "Loading Workers…",
            isEmpty: viewModel.hasFetchedData && viewModel.workers.isEmpty,
            emptyTitle: "No Workers Found",
            emptySystemImage: AppSymbol.workers,
            emptyDescription: "You haven't deployed any Cloudflare Workers scripts to this account yet.",
            emptyActionTitle: "Create Worker",
            emptyAction: { showingCreateWorkerSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && viewModel.filteredWorkers.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.workers.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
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
        .refreshable { await viewModel.fetchData() }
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
    @State private var isCreating = false
    @State private var errorMessage: String?

    private let templateCode = """
    export default {
      async fetch(request, env, ctx) {
        return new Response("Hello World from Cloudflare Workers!");
      }
    };
    """

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Worker Script Name", text: $name,
                        prompt: "my-worker", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Unique script identifier (e.g. auth-middleware).")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Worker")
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
                                try await viewModel.createWorker(name: name.trimmingCharacters(in: .whitespaces), code: templateCode)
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
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
