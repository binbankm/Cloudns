import SwiftUI

// MARK: - PagesBindingsView

// Apple HIG Compliant Cloudflare Pages Resource Bindings (KV, D1, R2, AI) & Environment Configuration

struct PagesBindingsView: View {
    let accountId: String
    let project: PagesProject
    @State private var selectedEnv = "production" // "production" | "preview"
    /// Localized "Production" / "Preview" for sentences (the raw value is the API environment key).
    private var selectedEnvLabel: String {
        String(localized: String.LocalizationValue(selectedEnv.capitalized))
    }

    // Resource Bindings State
    @State private var productionKV: [String: PagesKVBinding] = [:]
    @State private var previewKV: [String: PagesKVBinding] = [:]

    @State private var productionD1: [String: PagesD1Binding] = [:]
    @State private var previewD1: [String: PagesD1Binding] = [:]

    @State private var productionR2: [String: PagesR2Binding] = [:]
    @State private var previewR2: [String: PagesR2Binding] = [:]

    @State private var productionAI: [String: PagesAIBinding] = [:]
    @State private var previewAI: [String: PagesAIBinding] = [:]

    // Sheet & Alert States
    @State private var showingAttachResourceSheet = false
    @State private var resourceToUnbind: (name: String, type: String)?
    @State private var showingUnbindAlert = false
    @State private var isDeleting = false
    /// Whole-set PATCHes must start from a fresh fetch (see PagesVariablesView).
    @State private var freshProject: PagesProject?
    @State private var isLoadingFresh = true
    @State private var loadError: String?
    @State private var hasFreshData = false

    init(accountId: String, project: PagesProject) {
        self.accountId = accountId
        self.project = project
        _productionKV = State(initialValue: project.deploymentConfigs?.production?.kvNamespaces ?? [:])
        _previewKV = State(initialValue: project.deploymentConfigs?.preview?.kvNamespaces ?? [:])

        _productionD1 = State(initialValue: project.deploymentConfigs?.production?.d1Databases ?? [:])
        _previewD1 = State(initialValue: project.deploymentConfigs?.preview?.d1Databases ?? [:])

        _productionR2 = State(initialValue: project.deploymentConfigs?.production?.r2Buckets ?? [:])
        _previewR2 = State(initialValue: project.deploymentConfigs?.preview?.r2Buckets ?? [:])

        _productionAI = State(initialValue: project.deploymentConfigs?.production?.aiBindings ?? [:])
        _previewAI = State(initialValue: project.deploymentConfigs?.preview?.aiBindings ?? [:])
    }

    private var currentKV: [String: PagesKVBinding] {
        selectedEnv == "production" ? productionKV : previewKV
    }

    private var currentD1: [String: PagesD1Binding] {
        selectedEnv == "production" ? productionD1 : previewD1
    }

    private var currentR2: [String: PagesR2Binding] {
        selectedEnv == "production" ? productionR2 : previewR2
    }

    private var currentAI: [String: PagesAIBinding] {
        selectedEnv == "production" ? productionAI : previewAI
    }

    private var currentStorageResourcesCount: Int {
        currentKV.count + currentD1.count + currentR2.count + currentAI.count
    }

    private var currentConfig: PagesEnvConfig? {
        selectedEnv == "production" ? (freshProject ?? project).deploymentConfigs?.production : (freshProject ?? project).deploymentConfigs?.preview
    }

    private var productionResourcesCount: Int {
        productionKV.count + productionD1.count + productionR2.count + productionAI.count
    }

    private var previewResourcesCount: Int {
        previewKV.count + previewD1.count + previewR2.count + previewAI.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Environment Segmented Switcher
            Picker("Environment", selection: $selectedEnv) {
                Text("Production (\(productionResourcesCount))").tag("production")
                Text("Preview (\(previewResourcesCount))").tag("preview")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, LayoutSpacing.page)
            .padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))
            .onChange(of: selectedEnv) { _ in
                HapticManager.selection()
            }

            contentList
        }
        .background(Color(.systemGroupedBackground))
        .task { await refreshFromServer() }
        .refreshable { await refreshFromServer() }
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
                .disabled(!hasFreshData)
            }
        }
        .sheet(isPresented: $showingAttachResourceSheet) {
            PagesAttachResourceBindingSheetView(
                accountId: accountId,
                projectName: project.name,
                environment: selectedEnv,
                existingKV: currentKV,
                existingD1: currentD1,
                existingR2: currentR2,
                existingAI: currentAI
            ) { env, kv, d1, r2, ai in
                if env == "production" {
                    productionKV = kv
                    productionD1 = d1
                    productionR2 = r2
                    productionAI = ai
                } else {
                    previewKV = kv
                    previewD1 = d1
                    previewR2 = r2
                    previewAI = ai
                }
            }
        }
        .confirmationDialog("Unbind Resource", isPresented: $showingUnbindAlert, titleVisibility: .visible, presenting: resourceToUnbind) { res in
            Button("Unbind '\(res.name)'", role: .destructive) {
                Task { await unbindResource(name: res.name, type: res.type) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { res in
            Text("Are you sure you want to unbind \(res.type.uppercased()) resource '\(res.name)' from \(selectedEnvLabel)?")
        }
    }

    private func refreshFromServer() async {
        isLoadingFresh = true
        do {
            let fresh = try await PagesService.shared.getPagesProject(
                accountId: accountId, projectName: project.name
            )
            freshProject = fresh
            productionKV = fresh.deploymentConfigs?.production?.kvNamespaces ?? [:]
            previewKV = fresh.deploymentConfigs?.preview?.kvNamespaces ?? [:]
            productionD1 = fresh.deploymentConfigs?.production?.d1Databases ?? [:]
            previewD1 = fresh.deploymentConfigs?.preview?.d1Databases ?? [:]
            productionR2 = fresh.deploymentConfigs?.production?.r2Buckets ?? [:]
            previewR2 = fresh.deploymentConfigs?.preview?.r2Buckets ?? [:]
            productionAI = fresh.deploymentConfigs?.production?.aiBindings ?? [:]
            previewAI = fresh.deploymentConfigs?.preview?.aiBindings ?? [:]
            hasFreshData = true
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoadingFresh = false
    }

    private func unbindResource(name: String, type: String) async {
        guard hasFreshData else { return }
        isDeleting = true
        var updatedKV = currentKV
        var updatedD1 = currentD1
        var updatedR2 = currentR2
        var updatedAI = currentAI

        switch type {
        case "kv": updatedKV.removeValue(forKey: name)
        case "d1": updatedD1.removeValue(forKey: name)
        case "r2": updatedR2.removeValue(forKey: name)
        case "ai": updatedAI.removeValue(forKey: name)
        default: break
        }

        do {
            try await PagesService.shared.updatePagesResourceBindings(
                accountId: accountId,
                projectName: project.name,
                environment: selectedEnv,
                kvNamespaces: updatedKV,
                d1Databases: updatedD1,
                r2Buckets: updatedR2,
                aiBindings: updatedAI
            )
            withAnimation {
                if selectedEnv == "production" {
                    productionKV = updatedKV
                    productionD1 = updatedD1
                    productionR2 = updatedR2
                    productionAI = updatedAI
                } else {
                    previewKV = updatedKV
                    previewD1 = updatedD1
                    previewR2 = updatedR2
                    previewAI = updatedAI
                }
            }
            ToastManager.shared.showSuccess("Resource Unbound")
            HapticManager.notification(.success)
        } catch {
            ToastManager.shared.showError("Failed to Unbind Resource")
            HapticManager.notification(.error)
        }
        isDeleting = false
    }
}

extension PagesBindingsView {
    @ViewBuilder
    private var contentList: some View {
        List {
            // Inline, not a full-screen overlay: the snapshot and Compatibility
            // Settings below stay visible while fresh data loads.
            InlineLoadStatusSection(
                isLoading: isLoadingFresh,
                hasFetchedData: hasFreshData,
                errorMessage: hasFreshData ? nil : loadError
            ) {
                Task { await refreshFromServer() }
            }

            // MARK: - 1. KV Namespaces

            if !currentKV.isEmpty {
                Section(header: Text("KV Namespaces (\(currentKV.count))")) {
                    ForEach(Array(currentKV.keys.sorted()), id: \.self) { key in
                        IconListRow(
                            title: Text(verbatim: key),
                            subtitle: currentKV[key]?.namespaceId.map { Text(verbatim: $0) },
                            systemImage: AppSymbol.key
                        )
                        .contextMenu {
                            Button {
                                copyToClipboard(key, toast: "Binding Name Copied")
                            } label: {
                                Label("Copy Binding Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                resourceToUnbind = (name: key, type: "kv")
                                showingUnbindAlert = true
                            } label: {
                                Label("Unbind KV Namespace", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton("Unbind", systemImage: AppSymbol.delete) {
                                resourceToUnbind = (name: key, type: "kv")
                                showingUnbindAlert = true
                            }
                        }
                    }
                }
            }

            // MARK: - 2. D1 Databases

            if !currentD1.isEmpty {
                Section(header: Text("D1 Databases (\(currentD1.count))")) {
                    ForEach(Array(currentD1.keys.sorted()), id: \.self) { key in
                        IconListRow(
                            title: Text(verbatim: key),
                            subtitle: currentD1[key]?.id.map { Text(verbatim: $0) },
                            systemImage: AppSymbol.database
                        )
                        .contextMenu {
                            Button {
                                copyToClipboard(key, toast: "Binding Name Copied")
                            } label: {
                                Label("Copy Binding Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                resourceToUnbind = (name: key, type: "d1")
                                showingUnbindAlert = true
                            } label: {
                                Label("Unbind D1 Database", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton("Unbind", systemImage: AppSymbol.delete) {
                                resourceToUnbind = (name: key, type: "d1")
                                showingUnbindAlert = true
                            }
                        }
                    }
                }
            }

            // MARK: - 3. R2 Buckets

            if !currentR2.isEmpty {
                Section(header: Text("R2 Buckets (\(currentR2.count))")) {
                    ForEach(Array(currentR2.keys.sorted()), id: \.self) { key in
                        IconListRow(
                            title: Text(verbatim: key),
                            subtitle: currentR2[key]?.name.map { Text(verbatim: $0) },
                            systemImage: AppSymbol.drive
                        )
                        .contextMenu {
                            Button {
                                copyToClipboard(key, toast: "Binding Name Copied")
                            } label: {
                                Label("Copy Binding Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                resourceToUnbind = (name: key, type: "r2")
                                showingUnbindAlert = true
                            } label: {
                                Label("Unbind R2 Bucket", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton("Unbind", systemImage: AppSymbol.delete) {
                                resourceToUnbind = (name: key, type: "r2")
                                showingUnbindAlert = true
                            }
                        }
                    }
                }
            }

            // MARK: - 4. AI Models

            if !currentAI.isEmpty {
                Section(header: Text("Workers AI (\(currentAI.count))")) {
                    ForEach(Array(currentAI.keys.sorted()), id: \.self) { key in
                        IconListRow(
                            title: Text(verbatim: key),
                            systemImage: AppSymbol.ai
                        )
                        .contextMenu {
                            Button {
                                copyToClipboard(key, toast: "Binding Name Copied")
                            } label: {
                                Label("Copy Binding Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                resourceToUnbind = (name: key, type: "ai")
                                showingUnbindAlert = true
                            } label: {
                                Label("Unbind AI Binding", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton("Unbind", systemImage: AppSymbol.delete) {
                                resourceToUnbind = (name: key, type: "ai")
                                showingUnbindAlert = true
                            }
                        }
                    }
                }
            }

            if hasFreshData && currentStorageResourcesCount == 0 {
                Section {
                    InlineEmptyRow("Bind Cloudflare KV, D1, R2, or AI directly to this Pages project.")
                    FeatureButtonRow(title: "Attach Resource", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        showingAttachResourceSheet = true
                    }
                } header: {
                    Text("No Resource Bindings")
                }
            }

            // MARK: - 5. Compatibility Settings

            Section(header: Text("Compatibility Settings")) {
                LabeledValueRow(
                    title: "Compatibility Date",
                    value: currentConfig?.compatibilityDate ?? String(localized: "Default"),
                    isTechnical: true
                )

                if let flags = currentConfig?.compatibilityFlags, !flags.isEmpty {
                    LabeledValueRow(
                        title: "Compatibility Flags",
                        value: flags.joined(separator: ", "),
                        isTechnical: true
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}
