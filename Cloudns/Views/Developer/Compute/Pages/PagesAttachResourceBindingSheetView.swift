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
    /// Every env name already taken (incl. variables/secrets, queue producers).
    var takenNames: Set<String> = []
    let onSave: (String, [String: PagesKVBinding], [String: PagesD1Binding], [String: PagesR2Binding], [String: PagesAIBinding]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var bindingType = "kv" // "kv" | "d1" | "r2" | "ai"

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: bindingType),
            String(describing: variableName),
            String(describing: resourceTarget),
            String(describing: isCustomInput)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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
    /// Last auto-suggested variable name; a name the user typed themselves
    /// is never overwritten when the selected resource changes.
    @State private var lastAutoName = ""

    private func suggestName(_ suggestion: String) {
        // Resource titles may contain spaces/dots; env identifiers may not.
        var sanitized = suggestion.uppercased().map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" }
        while sanitized.first?.isNumber == true { sanitized.insert("_", at: 0) }
        let name = String(sanitized)
        if variableName.isEmpty || variableName == lastAutoName {
            variableName = name
            lastAutoName = name
        }
    }

    private var isDuplicateName: Bool {
        let name = variableName.trimmingCharacters(in: .whitespaces)
        return !name.isEmpty && (takenNames.contains(name)
            || existingKV[name] != nil || existingD1[name] != nil
            || existingR2[name] != nil || existingAI[name] != nil)
    }

    let bindingTypes = [
        ("KV Namespace", "kv"),
        ("D1 Database", "d1"),
        ("R2 Bucket", "r2"),
        ("Workers AI", "ai")
    ]

    private var canSave: Bool {
        let name = variableName.trimmingCharacters(in: .whitespaces)
        let hasTarget = bindingType == "ai" || !resourceTarget.trimmingCharacters(in: .whitespaces).isEmpty
        // One env name can hold one binding; reusing a name would silently
        // replace (or collide with) the existing binding.
        let nameTaken = takenNames.contains(name)
            || existingKV[name] != nil || existingD1[name] != nil
            || existingR2[name] != nil || existingAI[name] != nil
        return !name.isEmpty && hasTarget && !nameTaken && !isSaving
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Binding Type", icon: AppSymbol.attach,
                        selection: bindingType,
                        options: bindingTypes.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                    ) { bindingType = $0 }
                        .unifiedCardRow()
                        .onChange(of: bindingType) { newType in
                            resourceTarget = ""
                            autoSelectFirstResource(for: newType)
                        }
                }

                UnifiedCardSection(title: "Resource Selection") {
                    UnifiedCardGroup {
                        if isLoadingResources && bindingType != "ai" {
                            ToolLoadingRow(message: "Loading…")
                        } else if bindingType == "ai" {
                            IconListRow(
                                title: Text("Workers AI runtime binding requires no external ID."),
                                systemImage: AppSymbol.ai
                            )
                            .unifiedCardRow()
                        } else if !isCustomInput && hasExistingResources(for: bindingType) {
                            DropdownMenuRow(
                                title: LocalizedStringKey(resourcePickerLabel), icon: AppSymbol.package,
                                selection: resourceTarget,
                                options: resourcePickerOptions(for: bindingType).map {
                                    FeatureOption(value: $0.id, verbatim: $0.title)
                                }
                            ) { resourceTarget = $0 }
                                .unifiedCardRow()
                                .onChange(of: resourceTarget) { newId in
                                    updateBindingNameForSelectedTarget(targetId: newId, type: bindingType)
                                }
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Enter ID Manually", icon: AppSymbol.edit, trailing: { RowChevron() }) {
                                isCustomInput = true
                                resourceTarget = ""
                            }
                        } else {
                            LabeledFormField(
                                title: LocalizedStringKey(resourceTargetPlaceholder), text: $resourceTarget,
                                keyboard: .asciiCapable, isTechnical: true
                            )

                            if hasExistingResources(for: bindingType) {
                                UnifiedCardDivider()
                                FeatureButtonRow(title: "Choose from existing account resources", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                                    isCustomInput = false
                                    autoSelectFirstResource(for: bindingType)
                                }
                            }
                        }
                    }
                }

                UnifiedCardSection(
                    title: Text("Binding Variable Name"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            LabeledFormField(
                                title: "Variable Name", text: $variableName,
                                prompt: "DB or MY_KV", keyboard: .asciiCapable, isTechnical: true,
                                autocapitalization: .characters
                            )
                        }
                    },
                    footer: {
                        if isDuplicateName {
                            Text("A variable or secret with this name already exists.")
                                .font(DesignTokens.Typography.footnote)
                                .foregroundStyle(StatusTone.warning.textColor)
                        } else {
                            FeatureFooter(
                                text: """
                                The identifier to access this resource inside Pages Functions \
                                (e.g. context.env.\(variableName.isEmpty ? "MY_RESOURCE" : variableName)).
                                """
                            )
                        }
                    }
                )

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Attach Resource")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Attach") {
                        guard !isSaving else { return }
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
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSaving)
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
                suggestName(first.title)
            }
        case "d1":
            if let first = d1Databases.first {
                resourceTarget = first.uuid
                suggestName("DB")
            }
        case "r2":
            if let first = r2Buckets.first {
                resourceTarget = first.name
                suggestName("\(first.name)_BUCKET")
            }
        case "ai":
            suggestName("AI")
        default:
            break
        }
    }

    private func updateBindingNameForSelectedTarget(targetId: String, type: String) {
        switch type {
        case "kv":
            if let item = kvNamespaces.first(where: { $0.id == targetId }) {
                suggestName(item.title)
            }
        case "d1":
            if let item = d1Databases.first(where: { $0.uuid == targetId }) {
                suggestName(item.name)
            }
        case "r2":
            if let item = r2Buckets.first(where: { $0.name == targetId }) {
                suggestName("\(item.name)_BUCKET")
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
