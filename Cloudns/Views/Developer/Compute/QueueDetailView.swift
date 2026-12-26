import SwiftUI

// MARK: - QueueDetailView

// Apple HIG Compliant Cloudflare Queue Detail & Consumer/Producer Topology

struct QueueDetailView: View {
    let accountId: String
    let queue: CFQueue
    @ObservedObject var viewModel: QueuesViewModel
    @StateObject private var detailViewModel: QueueDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showingDeleteAlert = false
    @State private var showingPurgeAlert = false
    @State private var consumerTarget: ConsumerEditorTarget?
    @State private var consumerToDelete: CFQueueConsumer?
    @State private var showingConsumerDeleteAlert = false
    @State private var showingTestMessage = false

    /// Sheet item: `consumer == nil` adds the queue's one consumer.
    private struct ConsumerEditorTarget: Identifiable {
        let id: String
        let consumer: CFQueueConsumer?
    }

    init(accountId: String, queue: CFQueue, viewModel: QueuesViewModel) {
        self.accountId = accountId
        self.queue = queue
        self.viewModel = viewModel
        _detailViewModel = StateObject(wrappedValue: QueueDetailViewModel(accountId: accountId, queue: queue))
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.queue,
                    title: queue.queueName,
                    badges: headerBadges
                )
                .cardListRow()
            }
            overviewSection
            producersSection
            if !detailViewModel.hasFetchedData && detailViewModel.consumers.isEmpty {
                // Not loaded yet (or load failed): never claim "No Consumer" or
                // offer Add, which could create a duplicate.
                InlineLoadStatusSection(
                    isLoading: detailViewModel.isLoading,
                    hasFetchedData: detailViewModel.hasFetchedData,
                    errorMessage: detailViewModel.errorMessage
                ) {
                    Task { await detailViewModel.load() }
                }
            } else {
                consumersSection
            }
            dangerZoneSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle(queue.queueName)
        .task {
            if !detailViewModel.hasFetchedData { await detailViewModel.load() }
        }
        .refreshable {
            await detailViewModel.load()
            await viewModel.fetchQueues()
        }
        .sheet(item: $consumerTarget) { target in
            QueueConsumerEditorView(
                viewModel: detailViewModel, consumer: target.consumer,
                queueNames: viewModel.queues.map(\.queueName).filter { $0 != queue.queueName }
            )
        }
        .sheet(isPresented: $showingTestMessage) {
            QueueTestMessageView(viewModel: detailViewModel)
        }
        .confirmationDialog(
            "Delete Consumer", isPresented: $showingConsumerDeleteAlert,
            titleVisibility: .visible, presenting: consumerToDelete
        ) { consumer in
            Button("Delete Consumer", role: .destructive) {
                Task {
                    if await detailViewModel.succeeded({ await detailViewModel.deleteConsumer(consumer) }) {
                        ToastManager.shared.showSuccess("Consumer Deleted")
                        await viewModel.fetchQueues()
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Are you sure you want to delete this consumer? Messages will no longer be delivered from '\(queue.queueName)'.")
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete Queue", isPresented: $showingDeleteAlert, titleVisibility: .visible) {
            Button("Delete '\(queue.queueName)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteQueue(queueId: queue.id) }) {
                        ToastManager.shared.showSuccess("Queue Deleted")
                        HapticManager.notification(.success)
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to permanently delete queue '\(queue.queueName)'?")
        }
        .confirmationDialog("Purge Messages", isPresented: $showingPurgeAlert, titleVisibility: .visible) {
            Button("Purge All Messages in '\(queue.queueName)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.purgeQueue(queueId: queue.id) }) {
                        ToastManager.shared.showSuccess("Queue Purged")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to purge all unconsumed messages in '\(queue.queueName)'?")
        }
    }

    private var headerBadges: [HeaderBadge] {
        guard let paused = queue.settings?.deliveryPaused else {
            return [HeaderBadge("Unknown", style: .neutral)]
        }
        return paused
            ? [HeaderBadge("Paused", style: .status(.warning))]
            : [HeaderBadge("Active", style: .status(.success))]
    }

    @ViewBuilder
    private var overviewSection: some View {
        if queue.queueId != nil || queue.settings?.deliveryDelay != nil
            || queue.settings?.messageRetentionPeriod != nil {
            Section(header: Text("Queue Overview")) {
                if let id = queue.queueId {
                    LabeledValueRow(title: "Queue ID", value: id, isTechnical: true)
                }

                if let delay = queue.settings?.deliveryDelay {
                    LabeledValueRow(
                        title: "Delivery Delay",
                        value: Duration.seconds(delay).formatted(
                            .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)
                        )
                    )
                }

                if let ret = queue.settings?.messageRetentionPeriod {
                    LabeledValueRow(
                        title: "Retention Period",
                        value: Duration.seconds(ret).formatted(
                            .units(allowed: [.days, .hours, .minutes], width: .abbreviated)
                        )
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var producersSection: some View {
        if let producers = queue.producers, !producers.isEmpty {
            Section(header: Text("Producers (\(producers.count))")) {
                ForEach(producers) { p in
                    IconListRow(
                        title: Text(verbatim: p.script ?? p.service ?? String(localized: "Worker")),
                        systemImage: AppSymbol.produce
                    ) {
                        if let env = p.environment {
                            Text(verbatim: env).capsuleBadge(.neutral)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var consumersSection: some View {
        Section {
            if detailViewModel.consumers.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No Consumer")
                        .font(.body.weight(.medium))
                    InlineEmptyRow("No consumer is configured for this queue. Messages will accumulate until one is added.")
                }
                FeatureButtonRow(title: "Add Consumer", icon: AppSymbol.add, trailing: { RowChevron() }) {
                    consumerTarget = ConsumerEditorTarget(id: "new", consumer: nil)
                }
            } else {
                ForEach(detailViewModel.consumers) { consumer in
                    consumerRow(consumer)
                }
            }
            FeatureButtonRow(title: "Send Test Message", icon: AppSymbol.send, trailing: { RowChevron() }) {
                showingTestMessage = true
            }
        } header: {
            Text("Consumers (\(detailViewModel.consumers.count))")
        } footer: {
            if let error = detailViewModel.errorMessage, detailViewModel.hasFetchedData {
                Text(verbatim: error)
                    .foregroundStyle(StatusTone.error.textColor)
            }
        }
    }

    @ViewBuilder
    private func consumerRow(_ consumer: CFQueueConsumer) -> some View {
        IconListRow(
            title: Text(verbatim: consumerTitle(consumer)),
            subtitle: consumerSubtitle(consumer).isEmpty ? nil : Text(verbatim: consumerSubtitle(consumer)),
            systemImage: AppSymbol.consume
        ) {
            if !consumer.isEditableType {
                Text("Read Only").capsuleBadge(.neutral)
            }
        }
        .onTapGesture {
            if consumer.isEditableType {
                consumerTarget = ConsumerEditorTarget(id: consumer.id, consumer: consumer)
            }
        }
        .contextMenu {
            if consumer.isEditableType {
                Button {
                    consumerTarget = ConsumerEditorTarget(id: consumer.id, consumer: consumer)
                } label: {
                    Label("Edit Consumer", systemImage: AppSymbol.edit)
                }
            }
            Button(role: .destructive) {
                consumerToDelete = consumer
                showingConsumerDeleteAlert = true
                HapticManager.impact(.medium)
            } label: {
                Label("Delete Consumer", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ConfirmDeleteSwipeButton {
                consumerToDelete = consumer
                showingConsumerDeleteAlert = true
                HapticManager.impact(.medium)
            }
        }
    }

    private func consumerTitle(_ consumer: CFQueueConsumer) -> String {
        if let script = consumer.scriptName { return script }
        if consumer.type == "http_pull" { return String(localized: "HTTP Pull Consumer") }
        return consumer.type ?? String(localized: "Worker Consumer")
    }

    private func consumerSubtitle(_ consumer: CFQueueConsumer) -> String {
        var parts: [String] = []
        if consumer.type == "worker" { parts.append(String(localized: "Worker Consumer")) }
        if let batch = consumer.settings?.batchSize { parts.append("Batch: \(batch)") }
        if let retries = consumer.settings?.maxRetries { parts.append("Retries: \(retries)") }
        if let deadLetter = consumer.deadLetterQueue { parts.append("DLQ: \(deadLetter)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var dangerZoneSection: some View {
        Section(header: Text("Danger Zone")) {
            FeatureDestructiveRow(title: "Purge All Messages", icon: AppSymbol.purge) {
                showingPurgeAlert = true
            }
            FeatureDestructiveRow(title: "Delete Queue", icon: AppSymbol.delete) {
                showingDeleteAlert = true
            }
        }
    }
}
