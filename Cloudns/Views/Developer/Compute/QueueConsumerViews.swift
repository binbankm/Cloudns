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
            Form {
                Section {
                    if draft.isNew {
                        Picker("Consumer Type", selection: $draft.type) {
                            Text("Worker Consumer").tag("worker")
                            Text("HTTP Pull Consumer").tag("http_pull")
                        }
                        .pickerStyle(.segmented)
                    } else {
                        LabeledValueRow(
                            title: "Consumer Type",
                            value: draft.isWorker
                                ? String(localized: "Worker Consumer")
                                : String(localized: "HTTP Pull Consumer")
                        )
                    }
                    if draft.isWorker {
                        if draft.isNew, !scriptChoices.isEmpty {
                            Picker(selection: $draft.scriptName) {
                                Text("Choose a Worker.").tag("")
                                ForEach(scriptChoices) { $0.label.tag($0.value) }
                            } label: {
                                FeatureRowLabel(title: "Worker", icon: AppSymbol.workers)
                            }
                            .pickerStyle(.menu)
                            .selectableMenuValue()
                        } else if draft.isNew {
                            LabeledFormField(title: "Worker", text: $draft.scriptName, prompt: "my-worker", isTechnical: true)
                        } else {
                            LabeledValueRow(title: "Worker", value: draft.scriptName, isTechnical: true)
                        }
                    }
                    Picker(selection: $draft.deadLetterQueue) {
                        Text("None").tag("")
                        ForEach(queueNames, id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                        if !draft.deadLetterQueue.isEmpty, !queueNames.contains(draft.deadLetterQueue) {
                            Text(verbatim: draft.deadLetterQueue).tag(draft.deadLetterQueue)
                        }
                    } label: {
                        FeatureRowLabel(title: "Dead Letter Queue", icon: AppSymbol.queue)
                    }
                    .pickerStyle(.menu)
                    .selectableMenuValue()
                } footer: {
                    FeatureFooter(text: "A queue can have only one consumer. To switch type, delete the current consumer first.")
                    FeatureFooter(text: "Messages that fail after all retries go to the dead letter queue instead of being discarded.")
                }
                Section {
                    numberField("Batch Size", text: $draft.batchSize)
                    numberField("Max Retries", text: $draft.maxRetries)
                    numberField("Retry Delay (Seconds)", text: $draft.retryDelay)
                    if draft.isWorker {
                        numberField("Batch Wait (ms)", text: $draft.maxWaitTimeMs)
                        numberField("Max Concurrency", text: $draft.maxConcurrency)
                    } else {
                        numberField("Visibility Timeout (ms)", text: $draft.visibilityTimeoutMs)
                    }
                } header: {
                    Text("Settings")
                } footer: {
                    if draft.isWorker {
                        FeatureFooter(text: "Leave max concurrency empty to use the platform maximum.")
                    } else {
                        FeatureFooter(text: "The pulling service needs its own Cloudflare API token with Queues read and write permissions.")
                    }
                }
                PlanAwareErrorSection(message: viewModel.editorError)
            }
            .keyboardDismissible()
            .navigationTitle(draft.isNew ? LocalizedStringKey("Add Consumer") : LocalizedStringKey("Edit Consumer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving)
                }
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
    @State private var isSending = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if viewModel.consumers.isEmpty {
                    Section {
                        ResourceNoticeRow(
                            text: "This queue has no consumer, so the message will stay queued until one is added or it expires."
                        )
                    }
                }
                Section {
                    Picker("Content Type", selection: $draft.contentType) {
                        Text("Text").tag("text")
                        Text("JSON").tag("json")
                    }
                    .pickerStyle(.segmented)
                    VStack(alignment: .leading, spacing: 6) {
                        FeatureRowLabel(title: "Message Body", icon: AppSymbol.send)
                        TextField(text: $draft.body, axis: .vertical) {
                            Text("Message Body")
                        }
                        .lineLimit(4 ... 10)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                    Stepper(value: $draft.delaySeconds, in: 0 ... 86400, step: 60) {
                        LabeledContent {
                            Text(verbatim: "\(draft.delaySeconds)")
                                .foregroundStyle(themeAccent)
                                .monospacedDigit()
                        } label: {
                            FeatureRowLabel(title: "Delay (Seconds)", icon: AppSymbol.clock)
                        }
                    }
                    .tint(themeAccent)
                } footer: {
                    FeatureFooter(text: "This sends a real message to the queue. Your consumer will receive and process it.")
                }
                PlanAwareErrorSection(message: viewModel.editorError)
            }
            .keyboardDismissible()
            .navigationTitle("Send Test Message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { Task { await send() } }
                        .disabled(isSending)
                }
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
