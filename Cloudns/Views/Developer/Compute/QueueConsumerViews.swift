import Combine
import SwiftUI

// MARK: - Queue consumers & test message

//
// One consumer per queue (Worker or HTTP pull), managed from the queue detail page.
// Pulling messages over HTTP needs an API token held by the external service; this app
// only configures the consumer and can push a test message with the Global API Key.

@MainActor
final class QueueDetailViewModel: BaseLoadableViewModel {
    let accountId: String
    let queue: CFQueue
    @Published var consumers: [CFQueueConsumer] = []
    @Published var editorError: String?
    private let service: QueueServiceProtocol

    init(accountId: String, queue: CFQueue, service: QueueServiceProtocol = QueueService.shared) {
        self.accountId = accountId
        self.queue = queue
        self.service = service
        super.init()
        consumers = queue.consumers ?? []
    }

    /// The real queue id; the list falls back to the name when the API omits it.
    var queueId: String? { queue.queueId }

    func load() async {
        guard let queueId else {
            errorMessage = String(localized: "This queue has no ID yet. Refresh and try again.")
            return
        }
        await executeLoadingTask {
            self.consumers = try await self.service.listConsumers(accountId: self.accountId, queueId: queueId)
        }
    }

    func saveConsumer(_ draft: QueueConsumerDraft) async -> Bool {
        editorError = nil
        if let problem = draft.validationError {
            editorError = problem
            return false
        }
        guard let queueId else {
            editorError = String(localized: "This queue has no ID yet. Refresh and try again.")
            return false
        }
        do {
            try await service.saveConsumer(
                accountId: accountId, queueId: queueId, consumerId: draft.consumerId, body: draft.body
            )
            HapticManager.notification(.success)
            await load()
            return true
        } catch {
            editorError = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    func deleteConsumer(_ consumer: CFQueueConsumer) async {
        guard let queueId, let consumerId = consumer.consumerId else {
            reportActionFailure(String(localized: "This consumer has no ID yet. Refresh and try again."))
            return
        }
        do {
            try await service.deleteConsumer(accountId: accountId, queueId: queueId, consumerId: consumerId)
            await load()
        } catch {
            reportActionError(error)
        }
    }

    /// Sends the test message. Returns the reported backlog count, or `nil` on failure.
    func sendMessage(_ draft: QueueMessageDraft) async -> Int?? {
        editorError = nil
        if let problem = draft.validationError {
            editorError = problem
            return nil
        }
        guard let queueId, let body = draft.requestBody else {
            editorError = String(localized: "The body must be a valid JSON object.")
            return nil
        }
        do {
            let backlog = try await service.pushMessage(accountId: accountId, queueId: queueId, body: body)
            HapticManager.notification(.success)
            return .some(backlog)
        } catch {
            editorError = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return nil
        }
    }
}

// MARK: Consumer editor

struct QueueConsumerEditorView: View {
    @ObservedObject var viewModel: QueueDetailViewModel
    let queueNames: [String]
    @State private var draft: QueueConsumerDraft

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var scriptChoices: [ResourceChoice] = []
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: QueueDetailViewModel, consumer: CFQueueConsumer?, queueNames: [String]) {
        self.viewModel = viewModel
        self.queueNames = queueNames
        _draft = State(initialValue: QueueConsumerDraft(consumer: consumer))
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        if draft.isNew {
                            Picker("Consumer Type", selection: $draft.type) {
                                Text("Worker Consumer").tag("worker")
                                Text("HTTP Pull Consumer").tag("http_pull")
                            }
                            .pickerStyle(.segmented)
                            .unifiedCardRow()
                        } else {
                            LabeledValueRow(
                                title: "Consumer Type",
                                value: draft.isWorker
                                    ? String(localized: "Worker Consumer")
                                    : String(localized: "HTTP Pull Consumer")
                            )
                        }
                        UnifiedCardDivider()
                        if draft.isWorker {
                            if draft.isNew, !scriptChoices.isEmpty {
                                DropdownMenuRow(
                                    title: "Worker", icon: AppSymbol.workers,
                                    selection: draft.scriptName,
                                    options: [FeatureOption(value: "", title: "Choose a Worker.")]
                                        + scriptChoices.map { FeatureOption(choice: $0) }
                                ) { draft.scriptName = $0 }
                                    .unifiedCardRow()
                            } else if draft.isNew {
                                LabeledFormField(title: "Worker", text: $draft.scriptName, prompt: "my-worker", isTechnical: true)
                            } else {
                                LabeledValueRow(title: "Worker", value: draft.scriptName, isTechnical: true)
                            }
                            UnifiedCardDivider()
                        }
                        // A queue cannot be its own dead letter queue: `queueNames` excludes it.
                        DropdownMenuRow(
                            title: "Dead Letter Queue", icon: AppSymbol.queue,
                            selection: draft.deadLetterQueue,
                            options: [FeatureOption(value: "", title: "None")]
                                + queueNames.map { FeatureOption(value: $0, verbatim: $0) }
                                + (!draft.deadLetterQueue.isEmpty && !queueNames.contains(draft.deadLetterQueue)
                                    ? [FeatureOption(value: draft.deadLetterQueue, verbatim: draft.deadLetterQueue)] : [])
                        ) { draft.deadLetterQueue = $0 }
                            .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(text: "A queue can have only one consumer. To switch type, delete the current consumer first.")
                }
                UnifiedCardSection(
                    title: Text("Settings"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            numberField("Batch Size", text: $draft.batchSize)
                            UnifiedCardDivider()
                            numberField("Max Retries", text: $draft.maxRetries)
                            UnifiedCardDivider()
                            numberField("Retry Delay (Seconds)", text: $draft.retryDelay)
                            UnifiedCardDivider()
                            if draft.isWorker {
                                numberField("Batch Wait (ms)", text: $draft.maxWaitTimeMs)
                                UnifiedCardDivider()
                                numberField("Max Concurrency", text: $draft.maxConcurrency)
                            } else {
                                numberField("Visibility Timeout (ms)", text: $draft.visibilityTimeoutMs)
                            }
                        }
                    },
                    footer: {
                        if draft.isWorker {
                            FeatureFooter(text: "Leave max concurrency empty to use the platform maximum.")
                        } else {
                            FeatureFooter(text: "The pulling service needs its own Cloudflare API token with Queues read and write permissions.")
                        }
                    }
                )
                if let editorError = viewModel.editorError, !editorError.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: editorError)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle(draft.isNew ? LocalizedStringKey("Add Consumer") : LocalizedStringKey("Edit Consumer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving || (draft.isWorker && draft.scriptName.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .onAppear { viewModel.editorError = nil }
            .task { await loadScripts() }
        }
    }

    private func numberField(_ title: LocalizedStringKey, text: Binding<String>) -> some View {
        LabeledFormField(title: title, text: text, keyboard: .numberPad, isTechnical: true)
    }

    private func loadScripts() async {
        guard draft.isNew else { return }
        let loader = ZoneResourceSpecs.workerScriptChoices(
            accountId: viewModel.accountId, client: CloudflareJSONClient.shared, field: "script_name"
        )
        scriptChoices = (try? await loader())?["script_name"] ?? []
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        if await viewModel.saveConsumer(draft) {
            ToastManager.shared.showSuccess(draft.isNew ? "Consumer Created" : "Consumer Updated")
            dismiss()
        }
    }
}

// MARK: Test message

struct QueueTestMessageView: View {
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject var viewModel: QueueDetailViewModel
    @State private var draft = QueueMessageDraft()

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSending = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if viewModel.consumers.isEmpty {
                    UnifiedCardGroup {
                        ResourceNoticeRow(
                            text: "This queue has no consumer, so the message will stay queued until one is added or it expires."
                        )
                        .unifiedCardRow()
                    }
                }
                UnifiedCardSection {
                    UnifiedCardGroup {
                        Picker("Content Type", selection: $draft.contentType) {
                            Text("Text").tag("text")
                            Text("JSON").tag("json")
                        }
                        .pickerStyle(.segmented)
                        .unifiedCardRow()
                        UnifiedCardDivider()
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                            FeatureRowLabel(title: "Message Body", icon: AppSymbol.send)
                            TextField(text: $draft.body, axis: .vertical) {
                                Text(verbatim: "{\"hello\": \"world\"}")
                            }
                            .lineLimit(4 ... 10)
                            .font(DesignTokens.Typography.body.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
                        .unifiedCardRow()
                        UnifiedCardDivider()
                        Stepper(value: $draft.delaySeconds, in: 0 ... 86400, step: 60) {
                            LabeledContent {
                                Text(verbatim: Duration.seconds(draft.delaySeconds).formatted(
                                    .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)
                                ))
                                .foregroundStyle(themeAccent)
                                .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Delay (Seconds)", icon: AppSymbol.clock)
                            }
                        }
                        .tint(themeAccent)
                        .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(text: "This sends a real message to the queue. Your consumer will receive and process it.")
                }
                if let editorError = viewModel.editorError, !editorError.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: editorError)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Send Test Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { Task { await send() } }
                        .disabled(isSending || draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .interactiveDismissDisabled(isSending || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .onAppear { viewModel.editorError = nil }
        }
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        if let backlog = await viewModel.sendMessage(draft) {
            if let backlog {
                ToastManager.shared.showSuccess("Test Message Sent (Backlog: \(backlog))")
            } else {
                ToastManager.shared.showSuccess("Test Message Sent")
            }
            dismiss()
        }
    }
}
