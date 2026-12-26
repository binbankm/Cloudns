import SwiftUI

// MARK: - PagesVariablesView

// Apple HIG Compliant Cloudflare Pages Environment Variables & Secrets Vault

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
    @State private var showingAddVariableSheet = false
    @State private var variableToEdit: (name: String, value: PagesEnvVarValue)?
    @State private var varNameToDelete: String?
    @State private var showingDeleteAlert = false
    @State private var isDeleting = false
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

    private var plainVariables: [String: PagesEnvVarValue] {
        currentEnvVars.filter { !$0.value.isSecret }
    }

    private var secretVariables: [String: PagesEnvVarValue] {
        currentEnvVars.filter { $0.value.isSecret }
    }

    private var prodCount: Int { productionEnvVars.count }
    private var prevCount: Int { previewEnvVars.count }

    var body: some View {
        VStack(spacing: 0) {
            envPickerBar
            contentList
        }
        .background(Color(.systemGroupedBackground))
        .task { await refreshFromServer() }
        .refreshable { await refreshFromServer() }
        .navigationTitle("Variables & Secrets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddVariableSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Variable or Secret")
                .disabled(!hasFreshData)
            }
        }
        .sheet(isPresented: $showingAddVariableSheet) {
            PagesAddVariableSheetView(
                accountId: accountId,
                projectName: project.name,
                environment: selectedEnv,
                existingEnvVars: currentEnvVars,
                onSave: { updated in
                    if selectedEnv == "production" {
                        productionEnvVars = updated
                    } else {
                        previewEnvVars = updated
                    }
                }
            )
        }
        .sheet(item: Binding(
            get: { variableToEdit.map { EditVarItem(id: $0.name, name: $0.name, value: $0.value) } },
            set: { val in
                if let val {
                    variableToEdit = (val.name, val.value)
                } else {
                    variableToEdit = nil
                }
            }
        )) { item in
            PagesAddVariableSheetView(
                accountId: accountId,
                projectName: project.name,
                environment: selectedEnv,
                existingEnvVars: currentEnvVars,
                initialName: item.name,
                initialValue: item.value.value ?? "",
                initialIsSecret: item.value.isSecret,
                onSave: { updated in
                    if selectedEnv == "production" {
                        productionEnvVars = updated
                    } else {
                        previewEnvVars = updated
                    }
                }
            )
        }
        .confirmationDialog("Delete Variable", isPresented: $showingDeleteAlert, titleVisibility: .visible) {
            if let name = varNameToDelete {
                Button("Delete '\(name)'", role: .destructive) {
                    deleteVariable(name: name)
                }
            }
            Button("Cancel", role: .cancel) {
                varNameToDelete = nil
            }
        } message: {
            if let name = varNameToDelete {
                Text("Are you sure you want to delete environment variable '\(name)' from \(selectedEnvLabel) environment?")
            }
        }
    }

    @ViewBuilder
    private var envPickerBar: some View {
        Picker("Environment", selection: $selectedEnv) {
            Text("Production (\(prodCount))").tag("production")
            Text("Preview (\(prevCount))").tag("preview")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, LayoutSpacing.page)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
        .onChange(of: selectedEnv) { _ in
            HapticManager.selection()
        }
    }

    @ViewBuilder
    private var contentList: some View {
        List {
            // Inline states: a full-screen empty/loading overlay covered the
            // environment picker, so an empty Production hid Preview entirely.
            InlineLoadStatusSection(
                isLoading: isLoadingFresh,
                hasFetchedData: hasFreshData,
                errorMessage: hasFreshData ? nil : loadError
            ) {
                Task { await refreshFromServer() }
            }
            if hasFreshData && currentEnvVars.isEmpty {
                Section {
                    InlineEmptyRow("No environment variables or encrypted secrets configured for \(selectedEnvLabel) environment.")
                    FeatureButtonRow(title: "Add Variable or Secret", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        showingAddVariableSheet = true
                    }
                } header: {
                    Text("No Variables or Secrets")
                }
            }
            if !plainVariables.isEmpty {
                Section(header: Text("Plaintext Variables (\(plainVariables.count))")) {
                    ForEach(Array(plainVariables.keys.sorted()), id: \.self) { key in
                        if let val = plainVariables[key] {
                            Button {
                                HapticManager.impact(.light)
                                variableToEdit = (key, val)
                            } label: {
                                variableRow(key: key, value: val)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(key, toast: "Variable Name Copied")
                                } label: {
                                    Label("Copy Name", systemImage: AppSymbol.copy)
                                }

                                if let v = val.value, !v.isEmpty {
                                    Button {
                                        copyToClipboard(v, toast: "Variable Value Copied")
                                    } label: {
                                        Label("Copy Value", systemImage: AppSymbol.copy)
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    varNameToDelete = key
                                    showingDeleteAlert = true
                                } label: {
                                    Label("Delete", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    varNameToDelete = key
                                    showingDeleteAlert = true
                                }
                            }
                        }
                    }
                }
            }

            if !secretVariables.isEmpty {
                Section(header: Text("Encrypted Secrets (\(secretVariables.count))")) {
                    ForEach(Array(secretVariables.keys.sorted()), id: \.self) { key in
                        if let val = secretVariables[key] {
                            Button {
                                HapticManager.impact(.light)
                                variableToEdit = (key, val)
                            } label: {
                                variableRow(key: key, value: val)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(key, toast: "Secret Name Copied")
                                } label: {
                                    Label("Copy Name", systemImage: AppSymbol.copy)
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    varNameToDelete = key
                                    showingDeleteAlert = true
                                } label: {
                                    Label("Delete Secret", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    varNameToDelete = key
                                    showingDeleteAlert = true
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    @ViewBuilder
    private func variableRow(key: String, value: PagesEnvVarValue) -> some View {
        IconListRow(
            title: Text(verbatim: key),
            subtitle: value.isSecret
                ? Text(verbatim: "••••••••••••••••")
                : value.value.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) },
            systemImage: value.isSecret ? AppSymbol.lock : AppSymbol.textFormat
        ) {
            HStack(spacing: 6) {
                if value.isSecret {
                    Text("Secret").capsuleBadge(.accent)
                }
                RowChevron()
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

    private func deleteVariable(name: String) {
        guard hasFreshData else { return }
        guard !isDeleting else { return }
        isDeleting = true

        Task {
            var updated = currentEnvVars
            updated.removeValue(forKey: name)

            do {
                try await PagesService.shared.updatePagesEnvVars(
                    accountId: accountId,
                    projectName: project.name,
                    environment: selectedEnv,
                    envVars: updated
                )

                await MainActor.run {
                    if selectedEnv == "production" {
                        productionEnvVars.removeValue(forKey: name)
                    } else {
                        previewEnvVars.removeValue(forKey: name)
                    }
                    varNameToDelete = nil
                    isDeleting = false
                    ToastManager.shared.showSuccess("Variable Deleted")
                    HapticManager.notification(.success)
                }
            } catch {
                await MainActor.run {
                    isDeleting = false
                    varNameToDelete = nil
                    ToastManager.shared.showError("Failed to Delete Variable")
                    HapticManager.notification(.error)
                }
            }
        }
    }
}

// MARK: - Edit Item Wrapper

private struct EditVarItem: Identifiable {
    let id: String
    let name: String
    let value: PagesEnvVarValue
}

// MARK: - PagesAddVariableSheetView (Reusable across Pages module)

struct PagesAddVariableSheetView: View {
    let accountId: String
    let projectName: String
    let environment: String
    let existingEnvVars: [String: PagesEnvVarValue]
    var initialName: String = ""
    var initialValue: String = ""
    var initialIsSecret: Bool = false
    let onSave: ([String: PagesEnvVarValue]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var value: String
    @State private var isSecret: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        accountId: String,
        projectName: String,
        environment: String,
        existingEnvVars: [String: PagesEnvVarValue],
        initialName: String = "",
        initialValue: String = "",
        initialIsSecret: Bool = false,
        onSave: @escaping ([String: PagesEnvVarValue]) -> Void
    ) {
        self.accountId = accountId
        self.projectName = projectName
        self.environment = environment
        self.existingEnvVars = existingEnvVars
        self.initialName = initialName
        self.initialValue = initialValue
        self.initialIsSecret = initialIsSecret
        self.onSave = onSave
        _name = State(initialValue: initialName)
        _value = State(initialValue: initialValue)
        _isSecret = State(initialValue: initialIsSecret)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Variable Name", icon: AppSymbol.key, text: $name,
                        prompt: "API_KEY", keyboard: .asciiCapable, isTechnical: true, autocapitalization: .characters
                    )
                    .disabled(!initialName.isEmpty)

                    if isSecret {
                        LabeledFormField(
                            title: "Secret Value", icon: AppSymbol.lock, text: $value,
                            isTechnical: true, isSecure: true
                        )
                    } else {
                        LabeledFormField(
                            title: "Value", icon: AppSymbol.textFormat, text: $value,
                            isTechnical: true
                        )
                    }

                    FeatureToggleRow(title: "Encrypt Value (Secret)", icon: AppSymbol.lock, settingId: nil, isOn: isSecret) {
                        isSecret = $0
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(initialName.isEmpty ? LocalizedStringKey("Add Variable") : LocalizedStringKey("Edit Variable"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            var updated = existingEnvVars
                            let varKey = name.trimmingCharacters(in: .whitespaces)
                            let varVal = PagesEnvVarValue(
                                value: value,
                                type: isSecret ? "secret_text" : "plain_text"
                            )
                            updated[varKey] = varVal
                            do {
                                try await PagesService.shared.updatePagesEnvVars(
                                    accountId: accountId,
                                    projectName: projectName,
                                    environment: environment,
                                    envVars: updated
                                )
                                onSave(updated)
                                ToastManager.shared.showSuccess("Variable Saved")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
