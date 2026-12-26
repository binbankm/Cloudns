import SwiftUI

// MARK: - D1RowEditorView

// Apple HIG Compliant Cloudflare D1 SQL Row Editor & Insert Form

struct D1RowEditorView: View {
    @ObservedObject var viewModel: D1TableViewModel
    let existingRow: [String: String]?

    @Environment(\.dismiss) private var dismiss
    @State private var fieldValues: [String: String] = [:]
    @State private var isSaving = false

    private var isNewRow: Bool { existingRow == nil }

    private var editableColumns: [D1ColumnInfo] {
        viewModel.columns.filter { $0.name != "_rowid_" }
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
            Form {
                if let rowid = existingRow?["_rowid_"] {
                    Section {
                        LabeledValueRow(title: "Internal Identifier", value: rowid, isTechnical: true)
                    }
                }

                if editableColumns.isEmpty {
                    Section {
                        InlineEmptyRow("No editable columns detected.")
                    }
                } else {
                    Section {
                        ForEach(editableColumns) { col in
                            VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
                                // Type (and primary-key marker) sit above the field they describe.
                                HStack(spacing: 6) {
                                    if col.isPrimaryKey {
                                        Image(systemName: AppSymbol.key)
                                            .font(.caption)
                                            .foregroundStyle(.tint)
                                            .accessibilityHidden(true)
                                    }
                                    Spacer()
                                    Text(verbatim: col.type)
                                        .capsuleBadge(.neutral)
                                }

                                // Column names are user data, so the label is the verbatim name;
                                // NULL values were already mapped to blank in init.
                                LabeledFormField(
                                    title: LocalizedStringKey(col.name),
                                    text: Binding(
                                        get: { fieldValues[col.name] ?? "" },
                                        set: { fieldValues[col.name] = $0 }
                                    ),
                                    keyboard: .asciiCapable, isTechnical: true
                                )
                                .submitLabel(.done)

                                if let dflt = col.defaultValue, !dflt.isEmpty, dflt != "NULL" && dflt != "<null>" {
                                    Text("Default: \(dflt)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text(isNewRow ? LocalizedStringKey("New Row Values") : LocalizedStringKey("Edit Column Values"))
                    } footer: {
                        FeatureFooter(text: "Leave blank to use column defaults. Values are escaped before saving.")
                    }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isNewRow ? LocalizedStringKey("Insert Row") : LocalizedStringKey("Edit Row"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(isNewRow ? LocalizedStringKey("Insert") : LocalizedStringKey("Save")) {
                            saveRow()
                        }
                    }
                }
            }
        }
    }

    private func saveRow() {
        guard !isSaving else { return }
        isSaving = true
        let snapshot = fieldValues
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
