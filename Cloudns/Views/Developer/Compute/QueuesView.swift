import Foundation
import SwiftUI

// MARK: - QueuesView

// Apple HIG Compliant Cloudflare Queues Message Hub

struct QueuesView: View {
    let accountId: String
    @StateObject private var viewModel: QueuesViewModel
    @State private var showingCreateSheet = false
    @State private var queueToDelete: CFQueue?
    @State private var queueToPurge: CFQueue?
    @State private var showingDeleteAlert = false
    @State private var showingPurgeAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: QueuesViewModel(accountId: accountId))
    }

    var body: some View {
        queueListContent
            .navigationTitle("Queues")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingCreateSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Create Queue")
                }
            }
            .sheet(isPresented: $showingCreateSheet) {
                CreateQueueSheetView(viewModel: viewModel)
            }
            .confirmationDialog("Delete Queue", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: queueToDelete) { queue in
                Button("Delete '\(queue.queueName)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteQueue(queueId: queue.id) }) {
                            ToastManager.shared.showSuccess("Queue Deleted")
                            HapticManager.notification(.success)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { queue in
                Text("Are you sure you want to permanently delete '\(queue.queueName)'? Producers and consumers will fail to deliver.")
            }
            .confirmationDialog("Purge All Messages", isPresented: $showingPurgeAlert, titleVisibility: .visible, presenting: queueToPurge) { queue in
                Button("Purge All Messages in '\(queue.queueName)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.purgeQueue(queueId: queue.id) }) {
                            ToastManager.shared.showSuccess("Queue Purged")
                            HapticManager.notification(.success)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { queue in
                Text("Are you sure you want to purge all unconsumed messages in '\(queue.queueName)'? This action cannot be undone.")
            }
            .refreshable {
                await viewModel.fetchQueues()
            }
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchQueues()
                }
            }
    }

    @ViewBuilder
    private var queueListContent: some View {
        List {
            FeatureHintSection(summary: "Asynchronous message queue delivery")
            if !viewModel.queues.isEmpty {
                Section(header: Text("Message Queues (\(viewModel.queues.count))")) {
                    ForEach(viewModel.queues) { queue in
                        NavigationLink(destination: QueueDetailView(accountId: accountId, queue: queue, viewModel: viewModel)) {
                            queueRow(queue)
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(queue.queueName, toast: "Queue Name Copied")
                            } label: {
                                Label("Copy Queue Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(queue.id, toast: "Queue ID Copied")
                            } label: {
                                Label("Copy Queue ID", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                queueToPurge = queue
                                showingPurgeAlert = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Purge Messages", systemImage: AppSymbol.purge)
                            }

                            Button(role: .destructive) {
                                queueToDelete = queue
                                showingDeleteAlert = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Queue", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                queueToDelete = queue
                                showingDeleteAlert = true
                            }

                            Button {
                                HapticManager.impact(.light)
                                queueToPurge = queue
                                showingPurgeAlert = true
                            } label: {
                                Label("Purge", systemImage: AppSymbol.purge)
                            }
                            .tint(StatusTone.warning.color)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Message Queues…",
            isEmpty: viewModel.hasFetchedData && viewModel.queues.isEmpty,
            emptyTitle: "No Queues Configured",
            emptySystemImage: AppSymbol.queue,
            emptyDescription: "Cloudflare Queues provides reliable point-to-point asynchronous messaging between Workers.",
            emptyActionTitle: "Create Queue",
            emptyAction: { showingCreateSheet = true },
            errorMessage: (viewModel.hasFetchedData && viewModel.queues.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchQueues() } }
        )
    }

    @ViewBuilder
    private func queueRow(_ queue: CFQueue) -> some View {
        IconListRow(
            title: Text(verbatim: queue.queueName),
            subtitle: queueSubtitle(queue),
            systemImage: AppSymbol.queue,
            isActive: queue.settings?.deliveryPaused != true
        ) {
            if let producers = queue.producers, !producers.isEmpty {
                Text("\(producers.count) producers")
                    .capsuleBadge(.accent)
            } else {
                // Reflects `settings.delivery_paused` instead of always claiming the queue is active.
                let paused = queue.settings?.deliveryPaused == true
                Text(paused ? LocalizedStringKey("Paused") : LocalizedStringKey("Active"))
                    .capsuleBadge(paused ? .warning : .success)
            }
        }
    }

    private func queueSubtitle(_ queue: CFQueue) -> Text? {
        var parts: [Text] = []
        if let consumers = queue.consumers {
            parts.append(Text("\(consumers.count) Consumers"))
        }
        if let created = queue.createdOn, let date = DateFormatters.parseISO8601(created) {
            parts.append(Text("• Created \(date.displayFormatted(date: .abbreviated, time: .omitted))"))
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { $0 + Text(verbatim: " ") + $1 }
    }
}

// MARK: - CreateQueueSheetView (Inlined & Cohesive)

struct CreateQueueSheetView: View {
    @ObservedObject var viewModel: QueuesViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var queueName = ""
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Queue Name", text: $queueName,
                        prompt: "my-queue", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Name your queue using alphanumeric characters and dashes (e.g. auth-events-queue).")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Queue")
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
                            let success = await viewModel.createQueue(name: queueName.trimmingCharacters(in: .whitespaces))
                            if success {
                                ToastManager.shared.showSuccess("Queue Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } else {
                                ToastManager.shared.showError("Failed to Create Queue")
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(queueName.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
