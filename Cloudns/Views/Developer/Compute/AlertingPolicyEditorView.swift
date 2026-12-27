import SwiftUI

// MARK: - AlertingPolicyEditorView

// Create or edit a Notification policy. Alert types come from `available_alerts`, which only lists
// the types this account can create (it already reflects the account's plan and entitlements).

struct AlertingPolicyEditorView: View {
    @ObservedObject var viewModel: AlertingViewModel
    let policy: AlertingPolicy?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: AlertingPolicyDraft

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: draft), String(describing: newFilterKey)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false
    @State private var newFilterKey = ""

    init(viewModel: AlertingViewModel, policy: AlertingPolicy?) {
        self.viewModel = viewModel
        self.policy = policy
        _draft = State(initialValue: policy.map(AlertingPolicyDraft.init(policy:)) ?? AlertingPolicyDraft())
    }

    private var selectedType: AlertingAvailableType? {
        viewModel.alertType(for: draft.alertType)
    }

    private var suggestedFilterKeys: [String] {
        AlertingFilterKeys.keys(from: selectedType?.filterOptions).filter { draft.filters[$0] == nil }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    DeveloperStackedFormField(title: "Name", icon: AppSymbol.edit, text: $draft.name)
                    UnifiedCardDivider()
                    DeveloperStackedFormField(title: "Description (Optional)", icon: AppSymbol.info, text: $draft.description)
                    UnifiedCardDivider()
                    FeatureToggleRow(title: "Enable", icon: AppSymbol.notifications, settingId: nil, isOn: draft.enabled) {
                        draft.enabled = $0
                    }
                }

                typeSection
                destinationsSection
                filtersSection

                if let editorError = viewModel.editorError, !editorError.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: editorError)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle(policy == nil ? Text("New Policy") : Text("Edit Policy"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty
                                || draft.alertType.isEmpty)
                    }
                }
            }
            .onAppear { viewModel.editorError = nil }
        }
    }

    // MARK: Sections

    private var typeSection: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                DropdownMenuRow(
                    title: "Alert Type", icon: AppSymbol.notifications,
                    selection: draft.alertType,
                    options: [FeatureOption(value: "", title: "Choose…")]
                        + viewModel.availableTypes.map {
                            FeatureOption(value: $0.type, verbatim: $0.displayName ?? $0.type)
                        }
                        + (!draft.alertType.isEmpty && selectedType == nil
                            ? [FeatureOption(value: draft.alertType, verbatim: draft.alertType)] : [])
                ) { draft.alertType = $0 }
                    .unifiedCardRow()
                if let description = selectedType?.description, !description.isEmpty {
                    UnifiedCardDivider()
                    InlineEmptyRow(verbatim: description).unifiedCardRow()
                }
            }
        } footer: {
            FeatureFooter(text: "Only alert types available to this account are listed.")
        }
    }

    private var destinationsSection: some View {
        UnifiedCardSection(
            title: Text("Destinations"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    DeveloperStackedFormField(
                        title: "Email Addresses", icon: AppSymbol.email, text: $draft.emailsText,
                        prompt: "user@example.com, ops@example.com", keyboard: .emailAddress, isTechnical: true
                    )
                    ForEach(viewModel.webhooks) { hook in
                        UnifiedCardDivider()
                        Toggle(isOn: webhookBinding(hook.id)) {
                            IconListRow(
                                title: Text(verbatim: hook.name ?? hook.id),
                                subtitle: hook.url.map { Text(verbatim: $0) },
                                systemImage: AppSymbol.notifications
                            )
                        }
                        .unifiedCardRow()
                        .accessibilityLabel(Text(verbatim: hook.name ?? hook.id))
                    }
                    if !draft.preservedMechanisms.isEmpty {
                        UnifiedCardDivider()
                        InlineEmptyRow("Other destinations (such as PagerDuty) are kept unchanged.")
                            .unifiedCardRow()
                    }
                }
            },
            footer: {
                FeatureFooter(text: "Add webhook destinations in the Webhooks tab.")
            }
        )
    }

    private var filtersSection: some View {
        UnifiedCardSection(
            title: Text("Filters (Optional)"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    ForEach(draft.filters.keys.sorted(), id: \.self) { key in
                        // Filter keys are API identifiers, so the label is the verbatim key.
                        DeveloperStackedFormField(
                            verbatimTitle: key, text: filterBinding(key),
                            prompt: "value1, value2", isTechnical: true
                        )
                        .contextMenu {
                            Button(role: .destructive) {
                                draft.filters[key] = nil
                            } label: {
                                Label("Delete Filter", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete Filter")) {
                            draft.filters[key] = nil
                        }
                        UnifiedCardDivider()
                    }
                    if !suggestedFilterKeys.isEmpty {
                        Menu {
                            ForEach(suggestedFilterKeys, id: \.self) { key in
                                Button(key) { draft.filters[key] = "" }
                            }
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                FeatureRowLabel(title: "Add Filter", icon: AppSymbol.add)
                                Spacer(minLength: DesignTokens.Spacing.md)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        UnifiedCardDivider()
                    }
                    DeveloperStackedFormField(title: "Filter name", icon: AppSymbol.filter, text: $newFilterKey, isTechnical: true)
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add", icon: AppSymbol.add, trailing: { EmptyView() }) {
                        let key = newFilterKey.trimmingCharacters(in: .whitespaces)
                        guard !key.isEmpty else { return }
                        draft.filters[key] = draft.filters[key] ?? ""
                        newFilterKey = ""
                    }
                    .disabled(newFilterKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            },
            footer: {
                FeatureFooter(text: "Filters are only supported by some alert types. Leave empty to be notified about every event of this type.")
            }
        )
    }

    // MARK: Bindings

    private func webhookBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { draft.webhookIds.contains(id) },
            set: { isOn in
                if isOn {
                    draft.webhookIds.insert(id)
                } else {
                    draft.webhookIds.remove(id)
                }
            }
        )
    }

    private func filterBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { draft.filters[key] ?? "" },
            set: { draft.filters[key] = $0 }
        )
    }

    private func save() {
        isSaving = true
        Task {
            let saved = await viewModel.savePolicy(draft, policyId: policy?.id)
            isSaving = false
            if saved {
                if policy == nil {
                    ToastManager.shared.showSuccess("Policy Created")
                } else {
                    ToastManager.shared.showSuccess("Policy Updated")
                }
                dismiss()
            }
        }
    }
}
