import SwiftUI

// MARK: - AlertingPolicyEditorView

// Create or edit a Notification policy. Alert types come from `available_alerts`, which only lists
// the types this account can create (it already reflects the account's plan and entitlements).

struct AlertingPolicyEditorView: View {
    @ObservedObject var viewModel: AlertingViewModel
    let policy: AlertingPolicy?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: AlertingPolicyDraft
    @State private var isSaving = false
    @State private var newFilterKey = ""
    @State private var newFilterValues = ""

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
            Form {
                Section {
                    LabeledFormField(title: "Name", icon: AppSymbol.edit, text: $draft.name)
                    LabeledFormField(title: "Description (Optional)", icon: AppSymbol.info, text: $draft.description)
                    FeatureToggleRow(title: "Enable", icon: AppSymbol.notifications, settingId: nil, isOn: draft.enabled) {
                        draft.enabled = $0
                    }
                }

                typeSection
                destinationsSection
                filtersSection

                PlanAwareErrorSection(message: viewModel.editorError)
            }
            .keyboardDismissible()
            .navigationTitle(policy == nil ? Text("New Policy") : Text("Edit Policy"))
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                    }
                }
            }
            .onAppear { viewModel.editorError = nil }
        }
    }

    // MARK: Sections

    private var typeSection: some View {
        Section {
            Picker(selection: $draft.alertType) {
                Text("Choose…").tag("")
                ForEach(viewModel.availableTypes) { type in
                    Text(verbatim: type.displayName ?? type.type).tag(type.type)
                }
                if !draft.alertType.isEmpty && selectedType == nil {
                    Text(verbatim: draft.alertType).tag(draft.alertType)
                }
            } label: {
                FeatureRowLabel(title: "Alert Type", icon: AppSymbol.notifications)
            }
            .selectableMenuValue()
            if let description = selectedType?.description, !description.isEmpty {
                InlineEmptyRow(verbatim: description)
            }
        } footer: {
            FeatureFooter(text: "Only alert types available to this account are listed.")
        }
    }

    private var destinationsSection: some View {
        Section {
            LabeledFormField(
                title: "Email Addresses", icon: AppSymbol.email, text: $draft.emailsText,
                prompt: "user@example.com, ops@example.com", keyboard: .emailAddress, isTechnical: true
            )
            ForEach(viewModel.webhooks) { hook in
                Toggle(isOn: webhookBinding(hook.id)) {
                    IconListRow(
                        title: Text(verbatim: hook.name ?? hook.id),
                        subtitle: hook.url.map { Text(verbatim: $0) },
                        systemImage: AppSymbol.notifications
                    )
                }
            }
            if !draft.preservedMechanisms.isEmpty {
                InlineEmptyRow("Other destinations (such as PagerDuty) are kept unchanged.")
            }
        } header: {
            Text("Destinations")
        } footer: {
            FeatureFooter(text: "Add webhook destinations in the Webhooks tab.")
        }
    }

    private var filtersSection: some View {
        Section {
            ForEach(draft.filters.keys.sorted(), id: \.self) { key in
                // Filter keys are API identifiers, so the label is the verbatim key.
                LabeledFormField(
                    title: LocalizedStringKey(key), text: filterBinding(key),
                    prompt: "value1, value2", isTechnical: true
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    ConfirmDeleteSwipeButton {
                        draft.filters[key] = nil
                    }
                }
            }
            if !suggestedFilterKeys.isEmpty {
                Menu {
                    ForEach(suggestedFilterKeys, id: \.self) { key in
                        Button(key) { draft.filters[key] = "" }
                    }
                } label: {
                    FeatureRowLabel(title: "Add Filter", icon: AppSymbol.add)
                }
            }
            LabeledFormField(title: "Filter name", icon: AppSymbol.filter, text: $newFilterKey, isTechnical: true)
            FeatureButtonRow(title: "Add", icon: AppSymbol.add, trailing: { EmptyView() }) {
                let key = newFilterKey.trimmingCharacters(in: .whitespaces)
                guard !key.isEmpty else { return }
                draft.filters[key] = draft.filters[key] ?? ""
                newFilterKey = ""
            }
            .disabled(newFilterKey.trimmingCharacters(in: .whitespaces).isEmpty)
        } header: {
            Text("Filters (Optional)")
        } footer: {
            FeatureFooter(text: "Filters are only supported by some alert types. Leave empty to be notified about every event of this type.")
        }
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
