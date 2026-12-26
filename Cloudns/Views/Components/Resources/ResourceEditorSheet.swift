import SwiftUI

// MARK: - ResourceEditorSheet

/// The shared create / edit form for a `ResourceSpec` item. Fields Cloudflare does not allow to
/// change after creation are shown read-only when editing. Errors stay inside the sheet.
struct ResourceEditorSheet: View {
    @ObservedObject var viewModel: ResourceListViewModel
    let item: ResourceItem?
    @State private var draft: ResourceDraft
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(viewModel: ResourceListViewModel, item: ResourceItem?) {
        self.viewModel = viewModel
        self.item = item
        _draft = State(initialValue: ResourceDraft(fields: viewModel.spec.fields, item: item?.json))
    }

    private var spec: ResourceSpec { viewModel.spec }
    private var isNew: Bool { item == nil }
    private var canSave: Bool {
        !viewModel.isSaving && draft.missingFields(spec.fields, isNew: isNew).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if let notice = spec.notice {
                    Section { ResourceNoticeRow(text: notice) }
                }
                ForEach(spec.fields) { field in
                    fieldSection(field)
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isNew ? Text("Add") : Text("Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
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
            .interactiveDismissDisabled(viewModel.isSaving)
        }
    }

    @ViewBuilder
    private func fieldSection(_ field: ResourceField) -> some View {
        let locked = !isNew && !field.isEditableAfterCreate
        Section {
            ResourceFieldInput(field: field, icon: spec.icon, choices: viewModel.choices(for: field), draft: $draft)
                .disabled(locked)
        } header: {
            if field.kind == .multiline || field.kind == .json {
                Text(field.title)
            }
        } footer: {
            if locked {
                FeatureFooter(text: "This can't be changed after creation.")
            } else if let footnote = field.footnote {
                FeatureFooter(text: footnote)
            }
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
                .font(.caption.monospaced())
                .frame(minHeight: 120)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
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
            Picker(selection: text) {
                if !field.isRequired {
                    Text("Not Selected").tag("")
                }
                ForEach(choices) { choice in
                    choice.label.tag(choice.value)
                }
            } label: {
                Text(field.title)
            }
            .pickerStyle(.menu)
            .selectableMenuValue()
        }
    }
}
