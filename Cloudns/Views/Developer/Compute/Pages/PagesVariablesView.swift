import SwiftUI

// MARK: - PagesVariablesView

// The Pages project's "Variables and Secrets" page. The list, editor and
// delete confirmation are the shared ones in VariablesAndSecretsViews.swift,
// the same as on Workers; what is Pages-specific is the Production/Preview
// split and that the values are available at build time.

struct PagesVariablesView: View {
    let accountId: String
    let project: PagesProject
    @State private var selectedEnv = "production" // "production" | "preview"
    /// Localized "Production" / "Preview" for sentences (the raw value is the API environment key).
    private var selectedEnvLabel: String {
        String(localized: String.LocalizationValue(selectedEnv.capitalized))
    }

    // Environment Variables State
    @State private var productionEnvVars: [String: PagesEnvVarValue] = [:]
    @State private var previewEnvVars: [String: PagesEnvVarValue] = [:]

    // Sheets & Alerts
    @State private var searchText = ""
    @State private var showingAddSheet = false
    @State private var itemToEdit: VariableOrSecretItem?
    @State private var itemToDelete: VariableOrSecretItem?
    /// Whole-set PATCHes must start from a fresh fetch: the list snapshot may omit
    /// `deployment_configs`, and saving from it would delete unseen variables.
    @State private var isLoadingFresh = true
    @State private var loadError: String?
    @State private var hasFreshData = false

    init(accountId: String, project: PagesProject) {
        self.accountId = accountId
        self.project = project
        _productionEnvVars = State(initialValue: project.deploymentConfigs?.production?.envVars ?? [:])
        _previewEnvVars = State(initialValue: project.deploymentConfigs?.preview?.envVars ?? [:])
    }

    private var currentEnvVars: [String: PagesEnvVarValue] {
        selectedEnv == "production" ? productionEnvVars : previewEnvVars
    }

    private func items(secret: Bool) -> [VariableOrSecretItem] {
        currentEnvVars
            .filter { $0.value.isSecret == secret }
            // A secret's value is dropped even when this session just saved
            // it, so the editor never prefills it back.
            .map { VariableOrSecretItem(name: $0.key, value: secret ? nil : $0.value.value, isSecret: secret) }
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            envPickerBar
            VariablesAndSecretsList(
                variables: items(secret: false),
                secrets: items(secret: true),
                searchText: $searchText,
                isLoading: isLoadingFresh,
                hasFetchedData: hasFreshData,
                errorMessage: loadError,
                emptyDescription: "No variables or secrets for \(selectedEnvLabel) yet.",
                note: "Available at build time. Production and Preview are configured separately, and changes apply to new deployments.",
                onAdd: { showingAddSheet = true },
                onEdit: { itemToEdit = $0 },
                onDelete: { itemToDelete = $0 },
                onRetry: { Task { await refreshFromServer() } },
                onRefresh: { await refreshFromServer() }
            )
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .task { await refreshFromServer() }
        .navigationTitle("Variables and Secrets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Variable or Secret")
                .disabled(!hasFreshData)
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            editor(initialItem: nil)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $itemToEdit) { item in
            editor(initialItem: item)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .variableOrSecretDeleteConfirmation(
            item: $itemToDelete,
            environmentLabel: selectedEnvLabel
        ) { item in
            try await deleteVariable(name: item.name)
        }
    }

    @ViewBuilder
    private var envPickerBar: some View {
        Picker("Environment", selection: $selectedEnv) {
            Text("Production (\(productionEnvVars.count))").tag("production")
            Text("Preview (\(previewEnvVars.count))").tag("preview")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, DesignTokens.Spacing.page)
        .padding(.vertical, DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.page)
        .onChange(of: selectedEnv) { _ in
            HapticManager.selection()
            searchText = ""
        }
    }

    /// Captures the environment selected when the sheet opens; the picker is
    /// not reachable while the sheet is up, so the save cannot land elsewhere.
    private func editor(initialItem: VariableOrSecretItem?) -> some View {
        let environment = selectedEnv
        let existing = currentEnvVars
        return VariableOrSecretEditorSheet(
            initialItem: initialItem,
            environmentLabel: selectedEnvLabel,
            existingNames: Set(existing.keys)
        ) { name, value, isSecret in
            let entry = PagesEnvVarValue(
                value: value,
                type: isSecret ? "secret_text" : "plain_text"
            )
            // Send only the changed entry: resending the whole set resends
            // existing secrets with no value, which must never overwrite them.
            try await PagesService.shared.updatePagesEnvVars(
                accountId: accountId,
                projectName: project.name,
                environment: environment,
                envVars: [name: entry]
            )
            await MainActor.run {
                if environment == "production" {
                    productionEnvVars[name] = entry
                } else {
                    previewEnvVars[name] = entry
                }
            }
        }
    }

    private func refreshFromServer() async {
        isLoadingFresh = true
        do {
            let fresh = try await PagesService.shared.getPagesProject(
                accountId: accountId, projectName: project.name
            )
            productionEnvVars = fresh.deploymentConfigs?.production?.envVars ?? [:]
            previewEnvVars = fresh.deploymentConfigs?.preview?.envVars ?? [:]
            hasFreshData = true
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        isLoadingFresh = false
    }

    private func deleteVariable(name: String) async throws {
        guard hasFreshData else {
            throw NSError(
                domain: "Cloudns", code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Failed to Delete")]
            )
        }
        let environment = selectedEnv
        // Merge patch: the key must be sent as null, omission keeps it.
        try await PagesService.shared.updatePagesEnvVars(
            accountId: accountId,
            projectName: project.name,
            environment: environment,
            envVars: [:],
            deletedKeys: [name]
        )
        await MainActor.run {
            if environment == "production" {
                productionEnvVars.removeValue(forKey: name)
            } else {
                previewEnvVars.removeValue(forKey: name)
            }
        }
    }
}
