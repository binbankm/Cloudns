import SwiftUI

// MARK: - Alerting webhook editor

//
// Creates a webhook destination (name, URL, optional secret) or renames an existing one.
// The URL and secret cannot be changed after creation, so editing shows them read-only.

struct AlertingWebhookEditorView: View {
    @ObservedObject var viewModel: AlertingViewModel
    @State private var draft: AlertingWebhookDraft
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: AlertingViewModel, webhook: AlertingWebhookDestination?) {
        self.viewModel = viewModel
        _draft = State(initialValue: AlertingWebhookDraft(webhook: webhook))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Name", text: $draft.name, prompt: "Ops alerts")
                    if draft.isNew {
                        LabeledFormField(
                            title: "URL", text: $draft.url,
                            prompt: "https://hooks.example.com/alerts",
                            keyboard: .URL, isTechnical: true
                        )
                        LabeledFormField(title: "Secret (Optional)", text: $draft.secret, prompt: "Optional", isSecure: true)
                    } else {
                        LabeledValueRow(title: "URL", value: draft.url, isTechnical: true)
                    }
                } footer: {
                    if draft.isNew {
                        FeatureFooter(
                            text: "The secret is sent in the cf-webhook-auth header. For Slack, Discord, Google Chat and Feishu it can be left empty."
                        )
                        FeatureFooter(text: "Generic webhooks are only delivered to a publicly reachable address on port 80 or 443.")
                    } else {
                        FeatureFooter(text: "The URL and secret can't be changed after creation. Delete this webhook and create a new one to change them.")
                    }
                }
                PlanAwareErrorSection(message: viewModel.editorError)
            }
            .keyboardDismissible()
            .navigationTitle(draft.isNew ? LocalizedStringKey("New Webhook") : LocalizedStringKey("Edit Webhook"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving)
                }
            }
            .onAppear { viewModel.editorError = nil }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        if await viewModel.saveWebhook(draft) {
            ToastManager.shared.showSuccess(draft.isNew ? "Webhook Created" : "Webhook Updated")
            dismiss()
        }
    }
}
