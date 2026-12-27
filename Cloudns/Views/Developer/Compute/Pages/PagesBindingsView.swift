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

    private var currentQueue: [String: PagesQueueBinding] {
        currentConfig?.queueProducers ?? [:]
    }

    private var currentStorageResourcesCount: Int {
        currentKV.count + currentD1.count + currentR2.count + currentAI.count + currentQueue.count
    }

    /// Names already taken in this environment (bindings, queue producers and
    /// variables/secrets share one env namespace).
    private var takenEnvNames: Set<String> {
        var names = Set(currentKV.keys).union(currentD1.keys).union(currentR2.keys)
            .union(currentAI.keys).union(currentQueue.keys)
        names.formUnion((currentConfig?.envVars ?? [:]).keys)
        return names
    }

    private var currentConfig: PagesEnvConfig? {
        selectedEnv == "production" ? (freshProject ?? project).deploymentConfigs?.production : (freshProject ?? project).deploymentConfigs?.preview
    }

    private var productionResourcesCount: Int {
        productionKV.count + productionD1.count + productionR2.count + productionAI.count
            + ((freshProject ?? project).deploymentConfigs?.production?.queueProducers?.count ?? 0)
    }

    private var previewResourcesCount: Int {
        previewKV.count + previewD1.count + previewR2.count + previewAI.count
            + ((freshProject ?? project).deploymentConfigs?.preview?.queueProducers?.count ?? 0)
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // Environment Segmented Switcher
            Picker("Environment", selection: $selectedEnv) {
                Text("Production (\(productionResourcesCount))").tag("production")
                Text("Preview (\(previewResourcesCount))").tag("preview")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.page)
            .onChange(of: selectedEnv) { _ in
                HapticManager.selection()
            }

            contentList
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .task { await refreshFromServer() }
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
                existingAI: currentAI,
                takenNames: takenEnvNames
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
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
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
        guard hasFreshData else {
            ToastManager.shared.showError("Failed to Unbind Resource")
            HapticManager.notification(.error)
            return
        }
        guard !isDeleting else { return }
        isDeleting = true
        let environment = selectedEnv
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
                environment: environment,
                kvNamespaces: updatedKV,
                d1Databases: updatedD1,
                r2Buckets: updatedR2,
                aiBindings: updatedAI
            )
            withAnimation(DesignTokens.Motion.standard) {
                if environment == "production" {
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
        UnifiedCardPage(onRefresh: { await refreshFromServer() }) {
            // Inline, not a full-screen overlay: the snapshot and Compatibility
            // Settings below stay visible while fresh data loads.
            InlineLoadStatusSection(
                isLoading: isLoadingFresh,
                hasFetchedData: hasFreshData,
                errorMessage: loadError
            ) {
                Task { await refreshFromServer() }
            }

            bindingSection(
                title: "KV Namespaces (\(currentKV.count))", type: "kv",
                icon: AppSymbol.key, unbindTitle: "Unbind KV Namespace",
                targets: currentKV.mapValues { $0.namespaceId }
            )
            bindingSection(
                title: "D1 Databases (\(currentD1.count))", type: "d1",
                icon: AppSymbol.database, unbindTitle: "Unbind D1 Database",
                targets: currentD1.mapValues { $0.id }
            )
            bindingSection(
                title: "R2 Buckets (\(currentR2.count))", type: "r2",
                icon: AppSymbol.drive, unbindTitle: "Unbind R2 Bucket",
                targets: currentR2.mapValues { $0.name }
            )
            bindingSection(
                title: "Workers AI (\(currentAI.count))", type: "ai",
                icon: AppSymbol.ai, unbindTitle: "Unbind AI Binding",
                targets: currentAI.mapValues { _ in String?.none }
            )

            if !currentQueue.isEmpty {
                UnifiedCardSection(title: Text("Queues (\(currentQueue.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(currentQueue.keys.sorted().enumerated()), id: \.element) { index, key in
                            IconListRow(
                                title: Text(verbatim: key),
                                subtitle: currentQueue[key]?.name.map { Text(verbatim: $0) },
                                systemImage: AppSymbol.queue
                            )
                            .unifiedCardRow()
                            .contextMenu {
                                Button {
                                    copyToClipboard(key, toast: "Binding Name Copied")
                                } label: {
                                    Label("Copy Binding Name", systemImage: AppSymbol.copy)
                                }
                            }
                            if index < currentQueue.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }

            if hasFreshData && currentStorageResourcesCount == 0 {
                UnifiedCardSection(title: "No Resource Bindings") {
                    UnifiedCardGroup {
                        InlineEmptyRow("Bind Cloudflare KV, D1, R2, or AI directly to this Pages project.")
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Attach Resource", icon: AppSymbol.add, trailing: { RowChevron() }) {
                            showingAttachResourceSheet = true
                        }
                    }
                }
            }

            // MARK: - 5. Compatibility Settings

            UnifiedCardSection(title: "Compatibility Settings") {
                UnifiedCardGroup {
                    LabeledValueRow(
                        title: "Compatibility Date",
                        value: currentConfig?.compatibilityDate ?? String(localized: "Default"),
                        isTechnical: true
                    )

                    if let flags = currentConfig?.compatibilityFlags, !flags.isEmpty {
                        UnifiedCardDivider()
                        LabeledValueRow(
                            title: "Compatibility Flags",
                            value: flags.joined(separator: ", "),
                            isTechnical: true
                        )
                    }
                }
            }
        }
    }

    /// One binding group (KV / D1 / R2 / AI); the four groups differ only in
    /// title, icon and target identifier.
    @ViewBuilder
    private func bindingSection(
        title: LocalizedStringKey, type: String, icon: String,
        unbindTitle: LocalizedStringKey, targets: [String: String?]
    ) -> some View {
        if !targets.isEmpty {
            UnifiedCardSection(title: Text(title)) {
                UnifiedCardGroup {
                    ForEach(Array(targets.keys.sorted().enumerated()), id: \.element) { index, key in
                        IconListRow(
                            title: Text(verbatim: key),
                            subtitle: targets[key].flatMap { $0 }.map { Text(verbatim: $0) },
                            systemImage: icon
                        )
                        .unifiedCardRow()
                        .contextMenu {
                            Button {
                                copyToClipboard(key, toast: "Binding Name Copied")
                            } label: {
                                Label("Copy Binding Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                resourceToUnbind = (name: key, type: type)
                                showingUnbindAlert = true
                            } label: {
                                Label(unbindTitle, systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text(unbindTitle)) {
                            resourceToUnbind = (name: key, type: type)
                            showingUnbindAlert = true
                        }
                        if index < targets.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
    }
}
