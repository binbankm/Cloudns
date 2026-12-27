import SwiftUI

// MARK: - Alerting webhook editor

//
// Creates a webhook destination (name, URL, optional secret) or renames an existing one.
// The URL and secret cannot be changed after creation, so editing shows them read-only.

struct AlertingWebhookEditorView: View {
    @ObservedObject var viewModel: AlertingViewModel
    @State private var draft: AlertingWebhookDraft

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: AlertingViewModel, webhook: AlertingWebhookDestination?) {
        self.viewModel = viewModel
        _draft = State(initialValue: AlertingWebhookDraft(webhook: webhook))
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Name", text: $draft.name, prompt: String(localized: "Ops alerts"))
                        UnifiedCardDivider()
                        if draft.isNew {
                            DeveloperStackedFormField(
                                title: "URL", text: $draft.url,
                                prompt: "https://hooks.example.com/alerts",
                                keyboard: .URL, isTechnical: true
                            )
                            UnifiedCardDivider()
                            LabeledFormField(title: "Secret (Optional)", text: $draft.secret, prompt: "Optional", isSecure: true)
                        } else {
                            LabeledValueRow(title: "URL", value: draft.url, isTechnical: true)
                        }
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
                if let editorError = viewModel.editorError, !editorError.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: editorError)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle(draft.isNew ? LocalizedStringKey("New Webhook") : LocalizedStringKey("Edit Webhook"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(isSaving || draft.name.trimmingCharacters(in: .whitespaces).isEmpty
                            || (draft.isNew && draft.url.trimmingCharacters(in: .whitespaces).isEmpty))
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
