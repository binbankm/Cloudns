import SwiftUI

// MARK: - Variables and Secrets (shared by Workers and Pages)

// Cloudflare presents the same "Variables and Secrets" page for a Worker and
// for a Pages project, so both screens are built from the components below:
// one list, one row, one editor sheet and one delete confirmation. The only
// differences left to the callers are the real ones — Pages splits Production
// and Preview and its values are available at build time, while a Worker's
// values exist at runtime and its build variables live elsewhere. Those are
// passed in as the environment label and the note under the list.

/// One plaintext variable or one secret, whichever page it came from.
/// A secret's value is never returned by the API, so `value` stays `nil`.
struct VariableOrSecretItem: Identifiable, Equatable {
    let name: String
    let value: String?
    let isSecret: Bool

    var id: String { (isSecret ? "secret:" : "variable:") + name }
}

// MARK: - List

struct VariablesAndSecretsList: View {
    let variables: [VariableOrSecretItem]
    let secrets: [VariableOrSecretItem]
    @Binding var searchText: String
    let isLoading: Bool
    let hasFetchedData: Bool
    let errorMessage: String?
    /// Shown when the page (or the selected Pages environment) has nothing yet.
    let emptyDescription: LocalizedStringKey
    /// The one place the two pages explain themselves differently.
    let note: LocalizedStringKey
    let onAdd: () -> Void
    let onEdit: (VariableOrSecretItem) -> Void
    let onDelete: (VariableOrSecretItem) -> Void
    let onRetry: () -> Void
    var onRefresh: (() async -> Void)?

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func filtered(_ items: [VariableOrSecretItem]) -> [VariableOrSecretItem] {
        let sorted = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !query.isEmpty else { return sorted }
        return sorted.filter {
            $0.name.localizedStandardContains(query)
                || (!$0.isSecret && ($0.value?.localizedStandardContains(query) ?? false))
        }
    }

    private var shownVariables: [VariableOrSecretItem] { filtered(variables) }
    private var shownSecrets: [VariableOrSecretItem] { filtered(secrets) }
    private var isEmpty: Bool { variables.isEmpty && secrets.isEmpty }

    var body: some View {
        UnifiedCardPage(onRefresh: onRefresh) {
            // Inline states, not a full-screen overlay: on Pages the
            // Production/Preview picker sits above this list and must stay
            // reachable while one environment is empty or still loading.
            InlineLoadStatusSection(
                isLoading: isLoading,
                hasFetchedData: hasFetchedData,
                errorMessage: errorMessage,
                onRetry: onRetry
            )

            if hasFetchedData && errorMessage == nil && isEmpty && query.isEmpty {
                UnifiedCardGroup {
                    InlineEmptyRow(emptyDescription).unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add Variable or Secret", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        onAdd()
                    }
                }
            } else if hasFetchedData && !isEmpty && shownVariables.isEmpty && shownSecrets.isEmpty {
                UnifiedCardGroup {
                    InlineEmptyRow("No Results for \"\(query)\"").unifiedCardRow()
                }
            }

            if !shownVariables.isEmpty {
                UnifiedCardSection(title: Text("Variables (\(shownVariables.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(shownVariables.enumerated()), id: \.element.id) { index, item in
                            row(item)
                            if index < shownVariables.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }

            if !shownSecrets.isEmpty {
                UnifiedCardSection(title: Text("Secrets (\(shownSecrets.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(shownSecrets.enumerated()), id: \.element.id) { index, item in
                            row(item)
                            if index < shownSecrets.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }

            if hasFetchedData && !isEmpty && query.isEmpty {
                Text(note)
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(DesignTokens.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DesignTokens.Spacing.xs)
            }
        }
        .expandableSearch(
            text: $searchText,
            prompt: "Search Variables and Secrets"
        )
    }

    @ViewBuilder
    private func row(_ item: VariableOrSecretItem) -> some View {
        Button {
            HapticManager.impact(.light)
            onEdit(item)
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                IconListRow(
                    title: Text(verbatim: item.name),
                    // Same two-line shape for both kinds: a secret shows the
                    // mask used for the tunnel token / Turnstile secret, an
                    // empty variable says so instead of collapsing the row.
                    subtitle: item.isSecret
                        ? Text(verbatim: "••••••••")
                        : (item.value.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) }
                            ?? Text("Not Set")),
                    systemImage: item.isSecret ? AppSymbol.lock : AppSymbol.textFormat
                )
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        .accessibilityValue(item.isSecret ? Text("Secret") : Text("Variable"))
        .contextMenu {
            Button {
                onEdit(item)
            } label: {
                Label(item.isSecret ? LocalizedStringKey("Edit Secret") : LocalizedStringKey("Edit Variable"), systemImage: AppSymbol.edit)
            }
            Button {
                copyToClipboard(item.name, toast: "Name Copied")
            } label: {
                Label("Copy Name", systemImage: AppSymbol.copy)
            }
            if let value = item.value, !value.isEmpty {
                Button {
                    copyToClipboard(value, toast: "Value Copied")
                } label: {
                    Label("Copy Value", systemImage: AppSymbol.copy)
                }
            }
            Divider()
            Button(role: .destructive) {
                HapticManager.impact(.medium)
                onDelete(item)
            } label: {
                Label(item.isSecret ? LocalizedStringKey("Delete Secret") : LocalizedStringKey("Delete Variable"), systemImage: AppSymbol.delete)
            }
        }
        .accessibilityAction(
            named: item.isSecret ? Text("Delete Secret") : Text("Delete Variable")
        ) {
            HapticManager.impact(.medium)
            onDelete(item)
        }
    }
}

// MARK: - Add / edit sheet

/// The one editor for both pages. `initialItem == nil` adds; otherwise the
/// name is fixed and the type may still change (variable ↔ secret).
/// `environmentLabel` is Pages-only: the environment being edited.
struct VariableOrSecretEditorSheet: View {
    var initialItem: VariableOrSecretItem?
    var environmentLabel: String?
    /// Names already taken, so adding never silently overwrites an entry;
    /// editing the entry itself is the way to change it.
    var existingNames: Set<String> = []
    let onSave: (_ name: String, _ value: String, _ isSecret: Bool) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: value),
            String(describing: isSecret)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var value: String
    @State private var isSecret: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        initialItem: VariableOrSecretItem? = nil,
        environmentLabel: String? = nil,
        existingNames: Set<String> = [],
        onSave: @escaping (_ name: String, _ value: String, _ isSecret: Bool) async throws -> Void
    ) {
        self.initialItem = initialItem
        self.environmentLabel = environmentLabel
        self.existingNames = existingNames
        self.onSave = onSave
        _name = State(initialValue: initialItem?.name ?? "")
        _value = State(initialValue: initialItem?.value ?? "")
        _isSecret = State(initialValue: initialItem?.isSecret ?? false)
    }

    private var isEditing: Bool { initialItem != nil }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var isDuplicate: Bool {
        !isEditing && !trimmedName.isEmpty && existingNames.contains(trimmedName)
    }

    private var nameHasSpaces: Bool {
        trimmedName.contains(where: { $0.isWhitespace })
    }

    private var title: LocalizedStringKey {
        if !isEditing { return "Add Variable or Secret" }
        return isSecret ? "Edit Secret" : "Edit Variable"
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        Picker("Type", selection: $isSecret) {
                            Text("Variable").tag(false)
                            Text("Secret").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(text: "Secrets are encrypted. Their values cannot be viewed after saving.")
                }

                UnifiedCardSection {
                    UnifiedCardGroup {
                        if let environmentLabel {
                            LabeledValueRow(title: "Environment", value: environmentLabel)
                            UnifiedCardDivider()
                        }
                        LabeledFormField(
                            title: "Name", icon: AppSymbol.key, text: $name,
                            prompt: "API_KEY", keyboard: .asciiCapable,
                            isTechnical: true, autocapitalization: .characters
                        )
                        .disabled(isEditing)
                        UnifiedCardDivider()

                        if isSecret {
                            DeveloperStackedFormField(
                                title: "Secret Value", icon: AppSymbol.lock, text: $value,
                                isTechnical: true, isSecure: true
                            )
                        } else {
                            DeveloperStackedFormField(
                                title: "Value", icon: AppSymbol.textFormat, text: $value,
                                isTechnical: true
                            )
                        }
                    }
                } footer: {
                    if isDuplicate {
                        Text("A variable or secret with this name already exists.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else if nameHasSpaces {
                        Text("Name cannot contain spaces.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(
                            trimmedName.isEmpty || isSaving || isDuplicate || nameHasSpaces
                                // A secret's current value is never returned, so the
                                // field starts empty; saving empty would wipe it.
                                // A brand-new secret with no value is equally useless.
                                || (isSecret && value.isEmpty)
                                || ((initialItem?.isSecret ?? false) && value.isEmpty)
                        )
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
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await onSave(trimmedName, value, isSecret)
                let toast: LocalizedStringKey = isEditing
                    ? (isSecret ? "Secret Updated" : "Variable Updated")
                    : (isSecret ? "Secret Saved" : "Variable Saved")
                ToastManager.shared.showSuccess(toast)
                HapticManager.notification(.success)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                HapticManager.notification(.error)
            }
            isSaving = false
        }
    }
}

// MARK: - Delete confirmation

extension View {
    /// The one delete confirmation for both pages; Pages passes its
    /// environment so the dialog names where the entry will be removed from.
    /// Success and failure toasts are handled here so they cannot drift apart.
    func variableOrSecretDeleteConfirmation(
        item: Binding<VariableOrSecretItem?>,
        environmentLabel: String? = nil,
        onDelete: @escaping (VariableOrSecretItem) async throws -> Void
    ) -> some View {
        confirmationDialog(
            item.wrappedValue?.isSecret == true ? LocalizedStringKey("Delete Secret") : LocalizedStringKey("Delete Variable"),
            isPresented: Binding(
                get: { item.wrappedValue != nil },
                set: { if !$0 { item.wrappedValue = nil } }
            ),
            titleVisibility: .visible,
            presenting: item.wrappedValue
        ) { entry in
            Button("Delete '\(entry.name)'", role: .destructive) {
                Task {
                    do {
                        try await onDelete(entry)
                        ToastManager.shared.showSuccess(entry.isSecret ? "Secret Deleted" : "Variable Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            if let environmentLabel {
                if entry.isSecret {
                    Text("Delete secret '\(entry.name)' from the \(environmentLabel) environment? This cannot be undone.")
                } else {
                    Text("Delete variable '\(entry.name)' from the \(environmentLabel) environment? This cannot be undone.")
                }
            } else if entry.isSecret {
                Text("Delete secret '\(entry.name)'? This cannot be undone.")
            } else {
                Text("Delete variable '\(entry.name)'? This cannot be undone.")
            }
        }
    }
}
