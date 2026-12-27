import SwiftUI

// MARK: - D1RowEditorView

// Apple HIG Compliant Cloudflare D1 SQL Row Editor & Insert Form

struct D1RowEditorView: View {
    @ObservedObject var viewModel: D1TableViewModel
    let existingRow: [String: String]?

    @Environment(\.dismiss) private var dismiss
    @State private var fieldValues: [String: String] = [:]

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: fieldValues) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false

    private var isNewRow: Bool { existingRow == nil }

    private var editableColumns: [D1ColumnInfo] {
        viewModel.columns.filter { $0.name != "_rowid_" }
    }

    /// Values as loaded (NULL shown blank); only differences are sent on
    /// update, so untouched NULLs and columns are never rewritten as "".
    private var initialValues: [String: String] {
        var map: [String: String] = [:]
        for col in editableColumns {
            let raw = existingRow?[col.name] ?? ""
            map[col.name] = (raw == "NULL" || raw == "<null>") ? "" : raw
        }
        return map
    }

    private var changedValues: [String: String] {
        let initial = initialValues
        return Dictionary(uniqueKeysWithValues: editableColumns.compactMap { col in
            let value = fieldValues[col.name] ?? ""
            return initial[col.name] != value ? (col.name, value) : nil
        })
    }

    private var canSave: Bool {
        !isSaving && !editableColumns.isEmpty && (isNewRow || !changedValues.isEmpty)
    }

    init(viewModel: D1TableViewModel, existingRow: [String: String]?) {
        self.viewModel = viewModel
        self.existingRow = existingRow

        var map: [String: String] = [:]
        for col in viewModel.columns {
            if let row = existingRow {
                let raw = row[col.name] ?? ""
                map[col.name] = (raw == "NULL" || raw == "<null>") ? "" : raw
            } else {
                map[col.name] = ""
            }
        }
        _fieldValues = State(initialValue: map)
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let rowid = existingRow?["_rowid_"] {
                    UnifiedCardGroup {
                        LabeledValueRow(title: "Internal Identifier", value: rowid, isTechnical: true)
                    }
                }

                if editableColumns.isEmpty {
                    UnifiedCardGroup {
                        InlineEmptyRow("No editable columns detected.")
                            .unifiedCardRow()
                    }
                } else {
                    UnifiedCardSection(
                        title: Text(isNewRow ? LocalizedStringKey("New Row Values") : LocalizedStringKey("Edit Column Values")),
                        trailing: { EmptyView() },
                        content: {
                            UnifiedCardGroup {
                                ForEach(Array(editableColumns.enumerated()), id: \.element.id) { index, col in
                                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
                                        // Column names are user data, so the label is the
                                        // verbatim name, never a localization key; the type
                                        // badge and primary-key marker sit on the label line.
                                        // NULL values were already mapped to blank in init.
                                        DeveloperStackedFormField(
                                            verbatimTitle: col.name,
                                            icon: col.isPrimaryKey ? AppSymbol.key : nil,
                                            badge: Text(verbatim: col.type),
                                            text: Binding(
                                                get: { fieldValues[col.name] ?? "" },
                                                set: { fieldValues[col.name] = $0 }
                                            ),
                                            keyboard: .asciiCapable, isTechnical: true
                                        )

                                        if let dflt = col.defaultValue, !dflt.isEmpty, dflt != "NULL" && dflt != "<null>" {
                                            Text("Default: \(dflt)")
                                                .font(DesignTokens.Typography.caption)
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                                                .padding(.bottom, DesignTokens.Spacing.lg)
                                        }
                                    }
                                    if index < editableColumns.count - 1 {
                                        UnifiedCardDivider()
                                    }
                                }
                            }
                        },
                        footer: {
                            FeatureFooter(text: isNewRow
                                ? "Leave blank to use column defaults. Values are escaped before saving."
                                : "Only changed values are saved. Blank clears a value to empty text.")
                        }
                    )
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isNewRow ? LocalizedStringKey("Insert Row") : LocalizedStringKey("Edit Row"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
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
                        Button(isNewRow ? LocalizedStringKey("Insert") : LocalizedStringKey("Save")) {
                            saveRow()
                        }
                        .disabled(!canSave)
                    }
                }
            }
        }
    }

    private func saveRow() {
        guard !isSaving else { return }
        isSaving = true
        // Insert sends all fields (blanks fall back to defaults in the view
        // model); update sends only what changed.
        let snapshot = isNewRow
            ? fieldValues.filter { editableColumns.map(\.name).contains($0.key) }
            : changedValues
        Task {
            let success: Bool
            if isNewRow {
                success = await viewModel.insertRow(values: snapshot)
            } else if let rowid = existingRow?["_rowid_"] {
                success = await viewModel.updateRow(rowid: rowid, values: snapshot)
            } else {
                success = false
            }

            await MainActor.run {
                isSaving = false
                if success {
                    ToastManager.shared.showSuccess(isNewRow ? LocalizedStringKey("Row Inserted") : LocalizedStringKey("Row Updated"))
                    HapticManager.notification(.success)
                    dismiss()
                } else {
                    ToastManager.shared.showError(isNewRow ? LocalizedStringKey("Failed to Insert Row") : LocalizedStringKey("Failed to Update Row"))
                    HapticManager.notification(.error)
                }
            }
        }
    }
}
