import SwiftUI

// MARK: - ResourceEditorSheet

/// The shared create / edit form for a `ResourceSpec` item. Fields Cloudflare does not allow to
/// change after creation are shown read-only when editing. Errors stay inside the sheet.
struct ResourceEditorSheet: View {
    @ObservedObject var viewModel: ResourceListViewModel
    let item: ResourceItem?
    @State private var draft: ResourceDraft
    @State private var errorMessage: String?
    @State private var showingDiscardConfirm = false
    private let initialValues: [String: ResourceValue]
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ResourceListViewModel, item: ResourceItem?) {
        self.viewModel = viewModel
        self.item = item
        let initialDraft = ResourceDraft(fields: viewModel.spec.fields, item: item?.json)
        _draft = State(initialValue: initialDraft)
        initialValues = initialDraft.values
    }

    private var hasUnsavedChanges: Bool { draft.values != initialValues }

    private var spec: ResourceSpec { viewModel.spec }
    private var isNew: Bool { item == nil }
    private var canSave: Bool {
        !viewModel.isSaving && draft.missingFields(spec.fields, isNew: isNew).isEmpty
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let notice = spec.notice {
                    UnifiedCardGroup { ResourceNoticeRow(text: notice).unifiedCardRow() }
                }
                ForEach(spec.fields) { field in
                    fieldSection(field)
                }
                if !draft.missingFields(spec.fields, isNew: isNew).isEmpty {
                    UnifiedCardGroup {
                        InlineEmptyRow("Fill in the required fields to save.").unifiedCardRow()
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isNew ? Text("Add") : Text("Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasUnsavedChanges {
                            showingDiscardConfirm = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(!canSave)
                    }
                }
            }
            // Short forms open at half height instead of taking the whole
            // screen; long forms keep the large detent. Both can be dragged.
            .presentationDetents(spec.fields.count <= 4 ? [.medium, .large] : [.large])
            .sheetPageBackground()
            .interactiveDismissDisabled(viewModel.isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    @ViewBuilder
    private func fieldSection(_ field: ResourceField) -> some View {
        let locked = !isNew && !field.isEditableAfterCreate
        // Multi-line editors have no inline label, so the field name is the
        // section header; single-line rows carry their own label.
        if field.kind == .multiline || field.kind == .json {
            UnifiedCardSection(title: field.title) {
                fieldGroup(field, locked: locked)
            } footer: {
                fieldFooter(field, locked: locked)
            }
        } else if locked || field.footnote != nil {
            UnifiedCardSection {
                fieldGroup(field, locked: locked)
            } footer: {
                fieldFooter(field, locked: locked)
            }
        } else {
            fieldGroup(field, locked: locked)
        }
    }

    private func fieldGroup(_ field: ResourceField, locked: Bool) -> some View {
        UnifiedCardGroup {
            ResourceFieldInput(field: field, icon: spec.icon, choices: viewModel.choices(for: field), draft: $draft)
                .disabled(locked)
        }
    }

    @ViewBuilder
    private func fieldFooter(_ field: ResourceField, locked: Bool) -> some View {
        if locked {
            FeatureFooter(text: "This can't be changed after creation.")
        } else if let footnote = field.footnote {
            FeatureFooter(text: footnote)
        }
    }

    private func save() async {
        errorMessage = nil
        if let error = await viewModel.save(draft: draft, item: item) {
            errorMessage = error
        } else {
            ToastManager.shared.showSuccess("Saved")
            dismiss()
        }
    }
}

// MARK: - ResourceFieldInput

/// The input control for one field, chosen by its kind.
struct ResourceFieldInput: View {
    let field: ResourceField
    let icon: String
    let choices: [ResourceChoice]
    @Binding var draft: ResourceDraft

    private var text: Binding<String> {
        Binding(get: { draft[field.path].text }, set: { draft[field.path] = .text($0) })
    }

    var body: some View {
        switch field.kind {
        case .text(let technical):
            LabeledFormField(title: field.title, text: text, prompt: field.prompt, isTechnical: technical)
        case .number:
            LabeledFormField(title: field.title, text: text, prompt: field.prompt, keyboard: .numberPad, isTechnical: true)
        case .list:
            LabeledFormField(title: field.title, text: text, prompt: field.prompt, isTechnical: true)
        case .multiline, .json:
            TextEditor(text: text)
                .font(DesignTokens.Typography.caption.monospaced())
                .accessibilityLabel(Text(field.title))
                .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .unifiedCardRow()
        case .secret:
            LabeledFormField(title: field.title, text: text, prompt: field.prompt, isSecure: true)
        case .toggle:
            FeatureToggleRow(title: field.title, icon: icon, settingId: nil, isOn: draft[field.path].bool) {
                draft[field.path] = .bool($0)
            }
        case .choice:
            choiceInput
        }
    }

    @ViewBuilder
    private var choiceInput: some View {
        if choices.isEmpty {
            // Runtime choices failed to load or there are none yet: let the value be typed.
            LabeledFormField(title: field.title, text: text, prompt: field.prompt, isTechnical: true)
        } else {
            DropdownMenuRow(
                title: field.title, icon: icon,
                selection: text.wrappedValue,
                options: (field.isRequired ? [] : [FeatureOption(value: "", title: "Not Selected")])
                    + choices.map { FeatureOption(choice: $0) }
            ) { text.wrappedValue = $0 }
                .unifiedCardRow()
        }
    }
}
