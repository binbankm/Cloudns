import SwiftUI

// MARK: - KVCreateNamespaceSheetView

struct KVCreateNamespaceSheetView: View {
    @ObservedObject var viewModel: KVViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var isCreating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Namespace Title", text: $title,
                        prompt: "MY_KV_NAMESPACE", keyboard: .asciiCapable, isTechnical: true, autocapitalization: .characters
                    )
                } footer: {
                    FeatureFooter(text: "Name your KV namespace (e.g. USER_SESSIONS).")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New KV Namespace")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await viewModel.createNamespace(title: title.trimmingCharacters(in: .whitespaces))
                                ToastManager.shared.showSuccess("Namespace Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}

// MARK: - D1CreateDatabaseSheetView

struct D1CreateDatabaseSheetView: View {
    @ObservedObject var viewModel: KVViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var isCreating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Database Name", text: $name,
                        prompt: "prod-users-db", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Unique SQLite database name across your account.")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New D1 Database")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await viewModel.createDatabase(name: name.trimmingCharacters(in: .whitespaces))
                                ToastManager.shared.showSuccess("Database Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
