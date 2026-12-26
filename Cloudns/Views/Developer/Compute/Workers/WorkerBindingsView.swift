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
        secretsViewModel.hasFetchedData ? secretsViewModel.resourceBindings : bindings.filter { $0.type != "secret_text" && $0.type != "plain_text" }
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
            .background(Color(uiColor: .systemGroupedBackground))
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
                }
            }
            .sheet(isPresented: $showingAttachResourceSheet) {
                WorkerAttachResourceBindingSheetView(accountId: accountId, viewModel: secretsViewModel)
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
            .refreshable {
                await secretsViewModel.fetchSecrets()
            }
            .task {
                if !secretsViewModel.hasFetchedData {
                    await secretsViewModel.fetchSecrets()
                }
            }
    }

    @ViewBuilder
    private var contentList: some View {
        List {
            resourcesSection
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: secretsViewModel.isLoading && !secretsViewModel.hasFetchedData,
            loadingMessage: "Loading Bindings…",
            isEmpty: secretsViewModel.hasFetchedData && resourceBindings.isEmpty,
            emptyTitle: "No Resource Bindings",
            emptySystemImage: AppSymbol.attach,
            emptyDescription: "Bind Cloudflare KV, D1, R2, Queues, or AI directly to this Worker.",
            emptyActionTitle: "Attach Resource",
            emptyAction: { showingAttachResourceSheet = true },
            errorMessage: (secretsViewModel.hasFetchedData && resourceBindings.isEmpty) ? secretsViewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await secretsViewModel.fetchSecrets() } }
        )
    }

    @ViewBuilder
    private var resourcesSection: some View {
        if !kvBindings.isEmpty {
            Section(header: Text("KV Namespaces (\(kvBindings.count))")) {
                ForEach(kvBindings) { b in bindingRow(b) }
            }
        }
        if !d1Bindings.isEmpty {
            Section(header: Text("D1 Databases (\(d1Bindings.count))")) {
                ForEach(d1Bindings) { b in bindingRow(b) }
            }
        }
        if !r2Bindings.isEmpty {
            Section(header: Text("R2 Buckets (\(r2Bindings.count))")) {
                ForEach(r2Bindings) { b in bindingRow(b) }
            }
        }
        if !queueBindings.isEmpty {
            Section(header: Text("Queues (\(queueBindings.count))")) {
                ForEach(queueBindings) { b in bindingRow(b) }
            }
        }
        if !aiBindings.isEmpty {
            Section(header: Text("Workers AI (\(aiBindings.count))")) {
                ForEach(aiBindings) { b in bindingRow(b) }
            }
        }
        if !otherBindings.isEmpty {
            Section(header: Text("Other Bindings (\(otherBindings.count))")) {
                ForEach(otherBindings) { b in bindingRow(b, showsTypeBadge: true) }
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
        .contextMenu {
            Button {
                copyToClipboard(binding.name, toast: "Variable Name Copied")
            } label: {
                Label("Copy Variable Name", systemImage: AppSymbol.copy)
            }

            let detail = bindingDetail(binding)
            if !detail.isEmpty {
                Button {
                    copyToClipboard(detail, toast: "Resource Target Copied")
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
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            ConfirmDeleteSwipeButton("Unbind", systemImage: AppSymbol.attach) {
                HapticManager.impact(.medium)
                bindingToDelete = binding
                showingUnbindAlert = true
            }
        }
    }

    private func bindingDetail(_ binding: WorkerBinding) -> String {
        if let ns = binding.namespaceId { return "Namespace: \(ns)" }
        if let db = binding.databaseId { return "Database: \(db)" }
        if let b = binding.bucketName { return "Bucket: \(b)" }
        if let q = binding.queueName { return "Queue: \(q)" }
        if let s = binding.service { return "Service: \(s)" }
        return ""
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

    let bindingTypes = [
        ("KV Namespace", "kv_namespace"),
        ("D1 Database", "d1"),
        ("R2 Bucket", "r2_bucket"),
        ("Queue", "queue"),
        ("Workers AI", "ai")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $bindingType) {
                        ForEach(bindingTypes, id: \.1) { label, value in
                            Text(verbatim: label).tag(value)
                        }
                    } label: {
                        FeatureRowLabel(title: "Resource Type", icon: AppSymbol.attach)
                    }
                    .selectableMenuValue()
                    .onChange(of: bindingType) { newType in
                        targetIdentifier = ""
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
                        Picker(selection: $targetIdentifier) {
                            ForEach(resourcePickerOptions(for: bindingType), id: \.id) { opt in
                                Text(verbatim: opt.title).tag(opt.id)
                            }
                        } label: {
                            FeatureRowLabel(title: LocalizedStringKey(resourcePickerLabel), icon: AppSymbol.attach)
                        }
                        .selectableMenuValue()
                        .onChange(of: targetIdentifier) { newId in
                            updateBindingNameForSelectedTarget(targetId: newId, type: bindingType)
                        }
                    } else {
                        LabeledFormField(
                            title: LocalizedStringKey(targetPlaceholder), text: $targetIdentifier,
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
                        title: "Variable Name", text: $bindingName,
                        prompt: "MY_KV", keyboard: .asciiCapable, isTechnical: true,
                        autocapitalization: .characters
                    )
                } header: {
                    Text("Binding Variable Name")
                } footer: {
                    FeatureFooter(
                        text: """
                        The JavaScript global identifier to access this resource in your code \
                        (e.g. env.\(bindingName.isEmpty ? "MY_RESOURCE" : bindingName)).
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
                            || isSaving
                    )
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
                if bindingName.isEmpty { bindingName = first.title.uppercased().replacingOccurrences(of: "-", with: "_") }
            }
        case "d1":
            if let first = d1Databases.first {
                targetIdentifier = first.uuid
                if bindingName.isEmpty { bindingName = "DB" }
            }
        case "r2_bucket":
            if let first = r2Buckets.first {
                targetIdentifier = first.name
                if bindingName.isEmpty { bindingName = "\(first.name.uppercased().replacingOccurrences(of: "-", with: "_"))_BUCKET" }
            }
        case "queue":
            if let first = queues.first {
                targetIdentifier = first.queueName
                if bindingName.isEmpty { bindingName = "\(first.queueName.uppercased().replacingOccurrences(of: "-", with: "_"))_QUEUE" }
            }
        case "ai":
            if bindingName.isEmpty { bindingName = "AI" }
        default:
            break
        }
    }

    private func updateBindingNameForSelectedTarget(targetId: String, type: String) {
        switch type {
        case "kv_namespace":
            if let item = kvNamespaces.first(where: { $0.id == targetId }) {
                bindingName = item.title.uppercased().replacingOccurrences(of: "-", with: "_")
            }
        case "d1":
            if let item = d1Databases.first(where: { $0.uuid == targetId }) {
                bindingName = item.name.uppercased().replacingOccurrences(of: "-", with: "_")
            }
        case "r2_bucket":
            if let item = r2Buckets.first(where: { $0.name == targetId }) {
                bindingName = "\(item.name.uppercased().replacingOccurrences(of: "-", with: "_"))_BUCKET"
            }
        case "queue":
            if let item = queues.first(where: { $0.queueName == targetId }) {
                bindingName = "\(item.queueName.uppercased().replacingOccurrences(of: "-", with: "_"))_QUEUE"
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
