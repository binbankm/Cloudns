import SwiftUI

// MARK: - PagesAttachResourceBindingSheetView

struct PagesAttachResourceBindingSheetView: View {
    let accountId: String
    let projectName: String
    let environment: String
    let existingKV: [String: PagesKVBinding]
    let existingD1: [String: PagesD1Binding]
    let existingR2: [String: PagesR2Binding]
    let existingAI: [String: PagesAIBinding]
    let onSave: (String, [String: PagesKVBinding], [String: PagesD1Binding], [String: PagesR2Binding], [String: PagesAIBinding]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var bindingType = "kv" // "kv" | "d1" | "r2" | "ai"
    @State private var variableName = ""
    @State private var resourceTarget = ""
    @State private var isCustomInput = false

    // Existing Account Resources
    @State private var kvNamespaces: [KVNamespace] = []
    @State private var d1Databases: [D1Database] = []
    @State private var r2Buckets: [R2Bucket] = []
    @State private var isLoadingResources = false

    @State private var isSaving = false
    @State private var errorMessage: String?

    let bindingTypes = [
        ("KV Namespace", "kv"),
        ("D1 Database", "d1"),
        ("R2 Bucket", "r2"),
        ("Workers AI", "ai")
    ]

    private var canSave: Bool {
        let hasName = !variableName.trimmingCharacters(in: .whitespaces).isEmpty
        let hasTarget = bindingType == "ai" || !resourceTarget.trimmingCharacters(in: .whitespaces).isEmpty
        return hasName && hasTarget && !isSaving
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $bindingType) {
                        ForEach(bindingTypes, id: \.1) { label, value in
                            Text(verbatim: label).tag(value)
                        }
                    } label: {
                        FeatureRowLabel(title: "Binding Type", icon: AppSymbol.attach)
                    }
                    .selectableMenuValue()
                    .onChange(of: bindingType) { newType in
                        resourceTarget = ""
                        autoSelectFirstResource(for: newType)
                    }
                }

                Section(header: Text("Resource Selection")) {
                    if bindingType == "ai" {
                        IconListRow(
                            title: Text("Workers AI runtime binding requires no external ID."),
                            systemImage: AppSymbol.ai
                        )
                    } else if !isCustomInput && hasExistingResources(for: bindingType) {
                        Picker(selection: $resourceTarget) {
                            ForEach(resourcePickerOptions(for: bindingType), id: \.id) { opt in
                                Text(verbatim: opt.title).tag(opt.id)
                            }
                        } label: {
                            FeatureRowLabel(title: LocalizedStringKey(resourcePickerLabel), icon: AppSymbol.attach)
                        }
                        .selectableMenuValue()
                        .onChange(of: resourceTarget) { newId in
                            updateBindingNameForSelectedTarget(targetId: newId, type: bindingType)
                        }
                    } else {
                        LabeledFormField(
                            title: LocalizedStringKey(resourceTargetPlaceholder), text: $resourceTarget,
                            keyboard: .asciiCapable, isTechnical: true
                        )

                        if hasExistingResources(for: bindingType) {
                            FeatureButtonRow(title: "Choose from existing account resources", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                                isCustomInput = false
                                autoSelectFirstResource(for: bindingType)
                            }
                        }
                    }
                }

                Section {
                    LabeledFormField(
                        title: "Variable Name", text: $variableName,
                        prompt: "DB or MY_KV", keyboard: .asciiCapable, isTechnical: true,
                        autocapitalization: .characters
                    )
                } header: {
                    Text("Binding Variable Name")
                } footer: {
                    FeatureFooter(
                        text: """
                        The identifier to access this resource inside Pages Functions \
                        (e.g. context.env.\(variableName.isEmpty ? "MY_RESOURCE" : variableName)).
                        """
                    )
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Attach Resource")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Attach") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            var updatedKV = existingKV
                            var updatedD1 = existingD1
                            var updatedR2 = existingR2
                            var updatedAI = existingAI
                            let varKey = variableName.trimmingCharacters(in: .whitespaces)
                            let target = resourceTarget.trimmingCharacters(in: .whitespaces)

                            switch bindingType {
                            case "kv": updatedKV[varKey] = PagesKVBinding(namespaceId: target)
                            case "d1": updatedD1[varKey] = PagesD1Binding(id: target)
                            case "r2": updatedR2[varKey] = PagesR2Binding(name: target)
                            case "ai": updatedAI[varKey] = PagesAIBinding(projectId: "")
                            default: break
                            }

                            do {
                                try await PagesService.shared.updatePagesResourceBindings(
                                    accountId: accountId,
                                    projectName: projectName,
                                    environment: environment,
                                    kvNamespaces: updatedKV,
                                    d1Databases: updatedD1,
                                    r2Buckets: updatedR2,
                                    aiBindings: updatedAI
                                )
                                onSave(environment, updatedKV, updatedD1, updatedR2, updatedAI)
                                ToastManager.shared.showSuccess("Resource Attached")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task {
                await fetchAccountResources()
            }
        }
    }

    private var resourcePickerLabel: String {
        switch bindingType {
        case "kv": return "KV Namespace"
        case "d1": return "D1 Database"
        case "r2": return "R2 Bucket"
        default: return "Resource"
        }
    }

    private var resourceTargetPlaceholder: String {
        switch bindingType {
        case "kv": return "KV Namespace ID"
        case "d1": return "D1 Database ID"
        case "r2": return "R2 Bucket Name"
        default: return "Target Identifier"
        }
    }

    private func hasExistingResources(for type: String) -> Bool {
        switch type {
        case "kv": return !kvNamespaces.isEmpty
        case "d1": return !d1Databases.isEmpty
        case "r2": return !r2Buckets.isEmpty
        default: return false
        }
    }

    private func resourcePickerOptions(for type: String) -> [(id: String, title: String)] {
        switch type {
        case "kv":
            return kvNamespaces.map { (id: $0.id, title: "\($0.title) (\($0.id.prefix(8))…)") }
        case "d1":
            return d1Databases.map { (id: $0.uuid, title: "\($0.name) (\($0.uuid.prefix(8))…)") }
        case "r2":
            return r2Buckets.map { (id: $0.name, title: $0.name) }
        default:
            return []
        }
    }

    private func autoSelectFirstResource(for type: String) {
        switch type {
        case "kv":
            if let first = kvNamespaces.first {
                resourceTarget = first.id
                if variableName.isEmpty { variableName = first.title.uppercased().replacingOccurrences(of: "-", with: "_") }
            }
        case "d1":
            if let first = d1Databases.first {
                resourceTarget = first.uuid
                if variableName.isEmpty { variableName = "DB" }
            }
        case "r2":
            if let first = r2Buckets.first {
                resourceTarget = first.name
                if variableName.isEmpty { variableName = "\(first.name.uppercased().replacingOccurrences(of: "-", with: "_"))_BUCKET" }
            }
        case "ai":
            if variableName.isEmpty { variableName = "AI" }
        default:
            break
        }
    }

    private func updateBindingNameForSelectedTarget(targetId: String, type: String) {
        switch type {
        case "kv":
            if let item = kvNamespaces.first(where: { $0.id == targetId }) {
                variableName = item.title.uppercased().replacingOccurrences(of: "-", with: "_")
            }
        case "d1":
            if let item = d1Databases.first(where: { $0.uuid == targetId }) {
                variableName = item.name.uppercased().replacingOccurrences(of: "-", with: "_")
            }
        case "r2":
            if let item = r2Buckets.first(where: { $0.name == targetId }) {
                variableName = "\(item.name.uppercased().replacingOccurrences(of: "-", with: "_"))_BUCKET"
            }
        default:
            break
        }
    }

    private func fetchAccountResources() async {
        isLoadingResources = true
        async let kvTask = try? KVService.shared.getKVNamespaces(accountId: accountId)
        async let d1Task = try? D1Service.shared.getD1Databases(accountId: accountId)
        async let r2Task = try? R2Service.shared.getR2Buckets(accountId: accountId)

        let (kvRes, d1Res, r2Res) = await (kvTask, d1Task, r2Task)

        await MainActor.run {
            self.kvNamespaces = kvRes ?? []
            self.d1Databases = d1Res ?? []
            self.r2Buckets = r2Res ?? []
            if kvRes == nil || d1Res == nil || r2Res == nil {
                // Empty pickers may mean a failed load, not "no resources".
                self.errorMessage = String(
                    localized: "Some account resources could not be loaded. You can still enter an ID manually."
                )
            }
            self.isLoadingResources = false
            if resourceTarget.isEmpty {
                autoSelectFirstResource(for: bindingType)
            }
        }
    }
}
