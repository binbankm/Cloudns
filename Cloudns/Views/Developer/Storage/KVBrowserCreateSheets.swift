import SwiftUI

// MARK: - KV / D1 create sheets

//
// One shared single-field create sheet; the two pages differ only in copy,
// validation and the create call, so they cannot drift apart.

private struct StorageCreateSheetView: View {
    let title: LocalizedStringKey
    let fieldTitle: LocalizedStringKey
    let prompt: String
    let footer: LocalizedStringKey
    let duplicateMessage: LocalizedStringKey
    let successToast: LocalizedStringKey
    var autocapitalization: TextInputAutocapitalization?
    let isDuplicate: (String) -> Bool
    let create: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: name) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool { !trimmedName.isEmpty && isDuplicate(trimmedName) }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: fieldTitle, text: $name,
                            prompt: prompt, keyboard: .asciiCapable, isTechnical: true,
                            autocapitalization: autocapitalization
                        )
                    }
                } footer: {
                    if duplicate {
                        Text(duplicateMessage)
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: footer)
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await create(trimmedName)
                                ToastManager.shared.showSuccess(successToast)
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(trimmedName.isEmpty || duplicate || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }
}

struct KVCreateNamespaceSheetView: View {
    @ObservedObject var viewModel: KVViewModel

    var body: some View {
        StorageCreateSheetView(
            title: "New KV Namespace",
            fieldTitle: "Namespace Title",
            prompt: "MY_KV_NAMESPACE",
            footer: "Name your KV namespace (e.g. USER_SESSIONS).",
            duplicateMessage: "A namespace with this title already exists.",
            successToast: "Namespace Created",
            autocapitalization: .characters,
            isDuplicate: { name in viewModel.namespaces.contains { $0.title == name } },
            create: { try await viewModel.createNamespace(title: $0) }
        )
    }
}

struct D1CreateDatabaseSheetView: View {
    @ObservedObject var viewModel: KVViewModel

    var body: some View {
        StorageCreateSheetView(
            title: "New D1 Database",
            fieldTitle: "Database Name",
            prompt: "prod-users-db",
            footer: "Unique SQLite database name across your account.",
            duplicateMessage: "A database with this name already exists.",
            successToast: "Database Created",
            isDuplicate: { name in viewModel.d1Databases.contains { $0.name == name } },
            create: { try await viewModel.createDatabase(name: $0) }
        )
    }
}
