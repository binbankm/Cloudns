import SwiftUI

// MARK: - WorkerBindingsView

// Apple HIG Compliant Cloudflare Worker Multi-Service Resource Binding Hub

struct WorkerBindingsView: View {
    let accountId: String
    let scriptName: String
    let bindings: [WorkerBinding]

    @StateObject private var secretsViewModel: WorkerSecretsViewModel
    @State private var showingAttachResourceSheet = false
    @State private var bindingToDelete: WorkerBinding?
    @State private var showingUnbindAlert = false

    init(accountId: String, scriptName: String, bindings: [WorkerBinding]) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.bindings = bindings
        _secretsViewModel = StateObject(wrappedValue: WorkerSecretsViewModel(accountId: accountId, scriptName: scriptName))
    }

    private var resourceBindings: [WorkerBinding] {
        secretsViewModel.hasLoadedBindings ? secretsViewModel.resourceBindings : bindings.filter { $0.type != "secret_text" && $0.type != "plain_text" }
    }

    // Grouped Resources
    private var kvBindings: [WorkerBinding] { resourceBindings.filter { $0.type == "kv_namespace" } }
    private var d1Bindings: [WorkerBinding] { resourceBindings.filter { $0.type == "d1" } }
    private var r2Bindings: [WorkerBinding] { resourceBindings.filter { $0.type == "r2_bucket" } }
    private var queueBindings: [WorkerBinding] { resourceBindings.filter { $0.type == "queue" } }
    private var aiBindings: [WorkerBinding] { resourceBindings.filter { $0.type == "ai" } }
    private var otherBindings: [WorkerBinding] { resourceBindings.filter { !["kv_namespace", "d1", "r2_bucket", "queue", "ai"].contains($0.type) } }

    var body: some View {
        contentList
            .background(DesignTokens.Colors.page.ignoresSafeArea())
            .navigationTitle("Resource Bindings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAttachResourceSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Attach Resource")
                    .disabled(!secretsViewModel.hasLoadedBindings)
                }
            }
            .sheet(isPresented: $showingAttachResourceSheet) {
                WorkerAttachResourceBindingSheetView(accountId: accountId, viewModel: secretsViewModel)
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Unbind Resource", isPresented: $showingUnbindAlert, titleVisibility: .visible, presenting: bindingToDelete) { binding in
                Button("Unbind '\(binding.name)'", role: .destructive) {
                    Task {
                        do {
                            try await secretsViewModel.deleteResourceBinding(name: binding.name)
                            ToastManager.shared.showSuccess("Resource Unbound")
                            HapticManager.notification(.success)
                        } catch {
                            ToastManager.shared.showError("Failed to Unbind Resource")
                            HapticManager.notification(.error)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { binding in
                Text("Are you sure you want to unbind resource '\(binding.name)' from Worker '\(scriptName)'?")
            }
            .task {
                if !secretsViewModel.hasFetchedData {
                    await secretsViewModel.fetchSecrets()
                }
            }
    }

    @ViewBuilder
    private var contentList: some View {
        UnifiedCardPage(onRefresh: { await secretsViewModel.fetchSecrets() }) {
            if secretsViewModel.hasLoadedBindings, !resourceBindings.isEmpty,
               let errorMessage = secretsViewModel.errorMessage {
                ErrorBanner(message: errorMessage)
            }
            resourcesSection
        }
        .listState(
            isLoading: secretsViewModel.isLoading && !secretsViewModel.hasFetchedData,
            loadingMessage: "Loading Bindings…",
            isEmpty: secretsViewModel.hasLoadedBindings && resourceBindings.isEmpty,
            emptyTitle: "No Resource Bindings",
            emptySystemImage: AppSymbol.attach,
            emptyDescription: "Bind Cloudflare KV, D1, R2, Queues, or AI directly to this Worker.",
            emptyActionTitle: "Attach Resource",
            emptyAction: { showingAttachResourceSheet = true },
            errorMessage: (secretsViewModel.hasFetchedData && !secretsViewModel.hasLoadedBindings
                && resourceBindings.isEmpty) ? secretsViewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await secretsViewModel.fetchSecrets() } }
        )
    }

    @ViewBuilder
    private var resourcesSection: some View {
        if !kvBindings.isEmpty {
            UnifiedCardSection(title: Text("KV Namespaces (\(kvBindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(kvBindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b)
                        if index < kvBindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        if !d1Bindings.isEmpty {
            UnifiedCardSection(title: Text("D1 Databases (\(d1Bindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(d1Bindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b)
                        if index < d1Bindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        if !r2Bindings.isEmpty {
            UnifiedCardSection(title: Text("R2 Buckets (\(r2Bindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(r2Bindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b)
                        if index < r2Bindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        if !queueBindings.isEmpty {
            UnifiedCardSection(title: Text("Queues (\(queueBindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(queueBindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b)
                        if index < queueBindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        if !aiBindings.isEmpty {
            UnifiedCardSection(title: Text("Workers AI (\(aiBindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(aiBindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b)
                        if index < aiBindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        if !otherBindings.isEmpty {
            UnifiedCardSection(title: Text("Other Bindings (\(otherBindings.count))")) {
                UnifiedCardGroup {
                    ForEach(Array(otherBindings.enumerated()), id: \.element.id) { index, b in
                        bindingRow(b, showsTypeBadge: true)
                        if index < otherBindings.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bindingRow(_ binding: WorkerBinding, showsTypeBadge: Bool = false) -> some View {
        IconListRow(
            title: Text(verbatim: binding.name),
            subtitle: bindingDetail(binding).isEmpty ? nil : Text(verbatim: bindingDetail(binding)),
            systemImage: bindingIcon(for: binding.type)
        ) {
            // Typed sections already name the type; only "Other" rows need the badge.
            if showsTypeBadge {
                Text(verbatim: bindingBadgeTitle(for: binding.type))
                    .capsuleBadge(.neutral)
            }
        }
        .unifiedCardRow()
        .contextMenu {
            Button {
                copyToClipboard(binding.name, toast: "Variable Name Copied")
            } label: {
                Label("Copy Variable Name", systemImage: AppSymbol.copy)
            }

            let target = bindingTarget(binding)
            if !target.isEmpty {
                Button {
                    copyToClipboard(target, toast: "Resource Target Copied")
                } label: {
                    Label("Copy Target ID", systemImage: AppSymbol.copy)
                }
            }

            Divider()

            Button(role: .destructive) {
                bindingToDelete = binding
                showingUnbindAlert = true
                HapticManager.impact(.medium)
            } label: {
                Label("Unbind Resource", systemImage: AppSymbol.attach)
            }
        }
        .accessibilityAction(named: Text("Unbind Resource")) {
            HapticManager.impact(.medium)
            bindingToDelete = binding
            showingUnbindAlert = true
        }
    }

    private func bindingDetail(_ binding: WorkerBinding) -> String {
        // Bare target only: the section header already names the type.
        bindingTarget(binding)
    }

    /// The bare target value, for copying.
    private func bindingTarget(_ binding: WorkerBinding) -> String {
        binding.namespaceId ?? binding.databaseId ?? binding.bucketName
            ?? binding.queueName ?? binding.service ?? ""
    }

    private func bindingIcon(for type: String) -> String {
        switch type.lowercased() {
        case "kv_namespace": return AppSymbol.key
        case "r2_bucket": return AppSymbol.drive
        case "d1": return AppSymbol.database
        case "queue": return AppSymbol.queue
        case "service": return AppSymbol.network
        case "durable_object_namespace": return AppSymbol.durableObjects
        case "hyperdrive": return AppSymbol.hyperdrive
        case "ai": return AppSymbol.ai
        default: return AppSymbol.package
        }
    }

    private func bindingBadgeTitle(for type: String) -> String {
        switch type.lowercased() {
        case "kv_namespace": return "KV"
        case "r2_bucket": return "R2"
        case "d1": return "D1"
        case "queue": return "Queue"
        case "service": return "Service"
        case "ai": return "AI"
        case "hyperdrive": return "Hyperdrive"
        default: return type.capitalized
        }
    }
}

// MARK: - WorkerAttachResourceBindingSheetView (Inlined & Cohesive)

struct WorkerAttachResourceBindingSheetView: View {
    let accountId: String
    @ObservedObject var viewModel: WorkerSecretsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var bindingType = "kv_namespace"

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: bindingType),
            String(describing: bindingName),
            String(describing: targetIdentifier),
            String(describing: isCustomInput)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var bindingName = ""
    @State private var targetIdentifier = ""
    @State private var isCustomInput = false

    // Existing Account Resources
    @State private var kvNamespaces: [KVNamespace] = []
    @State private var d1Databases: [D1Database] = []
    @State private var r2Buckets: [R2Bucket] = []
    @State private var queues: [CFQueue] = []
    @State private var isLoadingResources = false

    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Last auto-suggested variable name; a user-typed name is never overwritten.
    @State private var lastAutoName = ""

    private func suggestName(_ suggestion: String) {
        let sanitized = Self.sanitizedBindingName(suggestion)
        if bindingName.isEmpty || bindingName == lastAutoName {
            bindingName = sanitized
            lastAutoName = sanitized
        }
    }

    /// Resource titles may contain spaces/dots; env identifiers may not.
    private static func sanitizedBindingName(_ raw: String) -> String {
        var name = raw.uppercased().map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" }
        while name.first?.isNumber == true { name.insert("_", at: 0) }
        return String(name)
    }

    let bindingTypes = [
        ("KV Namespace", "kv_namespace"),
        ("D1 Database", "d1"),
        ("R2 Bucket", "r2_bucket"),
        ("Queue", "queue"),
        ("Workers AI", "ai")
    ]

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Resource Type", icon: AppSymbol.attach,
                        selection: bindingType,
                        options: bindingTypes.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                    ) { bindingType = $0 }
                        .unifiedCardRow()
                        .onChange(of: bindingType) { newType in
                            targetIdentifier = ""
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
                                selection: targetIdentifier,
                                options: resourcePickerOptions(for: bindingType).map {
                                    FeatureOption(value: $0.id, verbatim: $0.title)
                                }
                            ) { targetIdentifier = $0 }
                                .unifiedCardRow()
                                .onChange(of: targetIdentifier) { newId in
                                    updateBindingNameForSelectedTarget(targetId: newId, type: bindingType)
                                }
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Enter ID Manually", icon: AppSymbol.edit, trailing: { RowChevron() }) {
                                isCustomInput = true
                                targetIdentifier = ""
                            }
                        } else {
                            LabeledFormField(
                                title: LocalizedStringKey(targetPlaceholder), text: $targetIdentifier,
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
                                title: "Variable Name", text: $bindingName,
                                prompt: "MY_KV", keyboard: .asciiCapable, isTechnical: true,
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
                                The JavaScript global identifier to access this resource in your code \
                                (e.g. env.\(bindingName.isEmpty ? "MY_RESOURCE" : bindingName)).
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
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Attach") {
                        guard !isSaving else { return }
                        isSaving = true
                        errorMessage = nil
                        Task {
                            let name = bindingName.trimmingCharacters(in: .whitespaces)
                            let target = targetIdentifier.trimmingCharacters(in: .whitespaces)

                            let binding = WorkerBinding(
                                name: name,
                                type: bindingType,
                                namespaceId: bindingType == "kv_namespace" ? target : nil,
                                bucketName: bindingType == "r2_bucket" ? target : nil,
                                databaseId: bindingType == "d1" ? target : nil,
                                text: nil,
                                queueName: bindingType == "queue" ? target : nil
                            )

                            do {
                                try await viewModel.saveResourceBinding(binding: binding)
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
                    .disabled(
                        bindingName.trimmingCharacters(in: .whitespaces).isEmpty
                            || (bindingType != "ai" && targetIdentifier.trimmingCharacters(in: .whitespaces).isEmpty)
                            || isSaving || isDuplicateName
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
            .task {
                await fetchAccountResources()
            }
        }
    }

    /// Binding names share one namespace with variables and secrets.
    private var isDuplicateName: Bool {
        let name = bindingName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return false }
        return viewModel.resourceBindings.contains { $0.name == name }
            || viewModel.plainVariables.contains { $0.name == name }
            || viewModel.secrets.contains { $0.name == name }
    }

    private var resourcePickerLabel: String {
        switch bindingType {
        case "kv_namespace": return "KV Namespace"
        case "d1": return "D1 Database"
        case "r2_bucket": return "R2 Bucket"
        case "queue": return "Queue"
        default: return "Resource"
        }
    }

    private var targetPlaceholder: String {
        switch bindingType {
        case "kv_namespace": return "KV Namespace ID"
        case "d1": return "D1 Database ID"
        case "r2_bucket": return "R2 Bucket Name"
        case "queue": return "Queue Name"
        default: return "Target ID"
        }
    }

    private func hasExistingResources(for type: String) -> Bool {
        switch type {
        case "kv_namespace": return !kvNamespaces.isEmpty
        case "d1": return !d1Databases.isEmpty
        case "r2_bucket": return !r2Buckets.isEmpty
        case "queue": return !queues.isEmpty
        default: return false
        }
    }

    private func resourcePickerOptions(for type: String) -> [(id: String, title: String)] {
        switch type {
        case "kv_namespace":
            return kvNamespaces.map { (id: $0.id, title: "\($0.title) (\($0.id.prefix(8))…)") }
        case "d1":
            return d1Databases.map { (id: $0.uuid, title: "\($0.name) (\($0.uuid.prefix(8))…)") }
        case "r2_bucket":
            return r2Buckets.map { (id: $0.name, title: $0.name) }
        case "queue":
            return queues.map { (id: $0.queueName, title: $0.queueName) }
        default:
            return []
        }
    }

    private func autoSelectFirstResource(for type: String) {
        switch type {
        case "kv_namespace":
            if let first = kvNamespaces.first {
                targetIdentifier = first.id
                suggestName(first.title)
            }
        case "d1":
            if let first = d1Databases.first {
                targetIdentifier = first.uuid
                suggestName("DB")
            }
        case "r2_bucket":
            if let first = r2Buckets.first {
                targetIdentifier = first.name
                suggestName("\(first.name)_BUCKET")
            }
        case "queue":
            if let first = queues.first {
                targetIdentifier = first.queueName
                suggestName("\(first.queueName)_QUEUE")
            }
        case "ai":
            suggestName("AI")
        default:
            break
        }
    }

    private func updateBindingNameForSelectedTarget(targetId: String, type: String) {
        switch type {
        case "kv_namespace":
            if let item = kvNamespaces.first(where: { $0.id == targetId }) {
                suggestName(item.title)
            }
        case "d1":
            if let item = d1Databases.first(where: { $0.uuid == targetId }) {
                suggestName(item.name)
            }
        case "r2_bucket":
            if let item = r2Buckets.first(where: { $0.name == targetId }) {
                suggestName("\(item.name)_BUCKET")
            }
        case "queue":
            if let item = queues.first(where: { $0.queueName == targetId }) {
                suggestName("\(item.queueName)_QUEUE")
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
        async let queueTask = try? QueueService.shared.getQueues(accountId: accountId)

        let (kvRes, d1Res, r2Res, queueRes) = await (kvTask, d1Task, r2Task, queueTask)

        await MainActor.run {
            self.kvNamespaces = kvRes ?? []
            self.d1Databases = d1Res ?? []
            self.r2Buckets = r2Res ?? []
            self.queues = queueRes ?? []
            if kvRes == nil || d1Res == nil || r2Res == nil || queueRes == nil {
                self.errorMessage = String(
                    localized: "Some account resources could not be loaded. You can still enter an ID manually."
                )
            }
            self.isLoadingResources = false
            if targetIdentifier.isEmpty {
                autoSelectFirstResource(for: bindingType)
            }
        }
    }
}
