import SwiftUI

// MARK: - PagesGitSourceSection

// Git connection state and actions for a Pages project: show the connected
// repository, trigger a build of a branch, disconnect, or connect one.
// Connecting goes through `POST .../source`, which needs the provider's
// numeric owner/repository IDs and a previously authorized Cloudflare
// Workers & Pages app; the form says so instead of failing silently.

struct PagesGitSourceSection: View {
    @ObservedObject var viewModel: PagesProjectDetailViewModel
    let project: PagesProject

    @State private var showingConnectSheet = false
    @State private var showingTriggerSheet = false
    @State private var showingDisconnectConfirm = false
    @State private var isDisconnecting = false

    var body: some View {
        // Hidden entirely until the fetch settles (no source yet and no clean
        // fetch): an empty card would claim a state the page has not seen.
        if project.source != nil || (viewModel.hasFetchedData && viewModel.errorMessage == nil) {
            gitSection
        }
    }

    private var gitSection: some View {
        UnifiedCardSection(
            title: Text("Git Repository"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    if let source = project.source {
                        let config = source.config
                        LabeledValueRow(title: "Provider", value: providerName(source.type))
                        if let owner = config?.owner, let repo = config?.repoName {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "Repository", value: "\(owner)/\(repo)", isTechnical: true)
                        }
                        if let branch = config?.productionBranch ?? project.productionBranch {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "Production Branch", value: branch, isTechnical: true)
                        }
                        if let enabled = config?.productionDeploymentsEnabled ?? config?.deploymentsEnabled {
                            UnifiedCardDivider()
                            LabeledValueRow(
                                title: "Production Deployments",
                                value: String(localized: enabled ? "Enabled" : "Disabled"))
                        }
                        if let setting = config?.previewDeploymentSetting {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "Preview Deployments", value: previewSettingName(setting))
                        }

                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Trigger Deployment", icon: AppSymbol.run, trailing: { RowChevron() }) {
                            showingTriggerSheet = true
                        }
                        UnifiedCardDivider()
                        FeatureDestructiveRow(
                            title: "Disconnect Git Repository", icon: AppSymbol.link, isRunning: isDisconnecting
                        ) {
                            showingDisconnectConfirm = true
                        }
                        .disabled(isDisconnecting)
                    } else {
                        // Only claim "not connected" after a clean fetch: the list
                        // snapshot may omit `source`, and hasFetchedData is also
                        // true after a failed fetch. The footer below says the rest.
                        FeatureButtonRow(title: "Connect Git Repository", icon: AppSymbol.attach, trailing: { RowChevron() }) {
                            showingConnectSheet = true
                        }
                    }
                }
            },
            footer: {
                if project.source == nil && viewModel.hasFetchedData && viewModel.errorMessage == nil {
                    FeatureFooter(text: "No Git repository is connected. Connect one to deploy from Git; Direct Upload projects deploy by uploading assets.")
                }
            }
        )
        .sheet(isPresented: $showingConnectSheet) {
            PagesConnectSourceSheetView(viewModel: viewModel, project: project)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingTriggerSheet) {
            PagesTriggerDeploymentSheetView(viewModel: viewModel, project: project)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Disconnect Git Repository", isPresented: $showingDisconnectConfirm, titleVisibility: .visible
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await disconnect() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Automatic deployments from this repository will stop. Existing deployments stay online.")
        }
    }

    private func providerName(_ type: String?) -> String {
        switch type?.lowercased() {
        case "github": return "GitHub"
        case "gitlab": return "GitLab"
        default: return type ?? String(localized: "Unknown")
        }
    }

    private func previewSettingName(_ setting: String) -> String {
        switch setting.lowercased() {
        case "all": return String(localized: "All")
        case "none": return String(localized: "None")
        case "custom": return String(localized: "Custom")
        default: return setting
        }
    }

    private func disconnect() async {
        isDisconnecting = true
        do {
            try await viewModel.disconnectSource()
            ToastManager.shared.showSuccess("Git Repository Disconnected")
            HapticManager.notification(.success)
        } catch {
            ToastManager.shared.showError("Failed to Disconnect Git Repository")
            HapticManager.notification(.error)
        }
        isDisconnecting = false
    }
}

// MARK: - PagesConnectSourceSheetView

struct PagesConnectSourceSheetView: View {
    @ObservedObject var viewModel: PagesProjectDetailViewModel
    let project: PagesProject
    @Environment(\.dismiss) private var dismiss

    @State private var draft = PagesSourceDraft()

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isConnecting = false
    @State private var errorMessage: String?

    private var isValidDraft: Bool {
        draft.isComplete
            && [draft.ownerId, draft.repoId].allSatisfy {
                $0.trimmingCharacters(in: .whitespaces).allSatisfy { $0.isNumber }
            }
            && [draft.owner, draft.repoName, draft.productionBranch].allSatisfy {
                !$0.contains(where: { $0.isWhitespace })
            }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    Picker("Provider", selection: $draft.type) {
                        Text(verbatim: "GitHub").tag("github")
                        Text(verbatim: "GitLab").tag("gitlab")
                    }
                    .pickerStyle(.segmented)
                    .unifiedCardRow()
                }

                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Repository Owner", text: $draft.owner,
                            prompt: "octocat", keyboard: .asciiCapable, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Owner ID", text: $draft.ownerId,
                            prompt: "583231", keyboard: .numberPad, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Repository Name", text: $draft.repoName,
                            prompt: "my-site", keyboard: .asciiCapable, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Repository ID", text: $draft.repoId,
                            prompt: "123456789", keyboard: .numberPad, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Production Branch", text: $draft.productionBranch,
                            prompt: "main", keyboard: .asciiCapable, isTechnical: true)
                    }
                } footer: {
                    FeatureFooter(
                        text: "Authorize the Cloudflare Workers & Pages app for this owner first; the API cannot do it. IDs are the provider's numeric IDs.")
                }

                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Production Deployments", icon: AppSymbol.run,
                        settingId: nil, isOn: draft.productionDeploymentsEnabled
                    ) { draft.productionDeploymentsEnabled = $0 }
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Preview Deployments", icon: AppSymbol.reveal,
                        selection: draft.previewDeploymentSetting,
                        options: [
                            FeatureOption(value: "all", title: "All"),
                            FeatureOption(value: "none", title: "None"),
                            FeatureOption(value: "custom", title: "Custom")
                        ]
                    ) { draft.previewDeploymentSetting = $0 }
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Pull Request Comments", icon: AppSymbol.chat,
                        settingId: nil, isOn: draft.prCommentsEnabled
                    ) { draft.prCommentsEnabled = $0 }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Connect Git Repository")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isConnecting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") { Task { await connect() } }
                        .disabled(!isValidDraft || isConnecting)
                }
            }
            .interactiveDismissDisabled(isConnecting || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isConnecting)
            .onAppear {
                if let branch = project.productionBranch, !branch.isEmpty {
                    draft.productionBranch = branch
                }
            }
        }
    }

    private func connect() async {
        isConnecting = true
        errorMessage = nil
        do {
            try await viewModel.connectSource(draft: draft)
            ToastManager.shared.showSuccess("Git Repository Connected")
            HapticManager.notification(.success)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.notification(.error)
        }
        isConnecting = false
    }
}

// MARK: - PagesTriggerDeploymentSheetView

struct PagesTriggerDeploymentSheetView: View {
    @ObservedObject var viewModel: PagesProjectDetailViewModel
    let project: PagesProject
    @Environment(\.dismiss) private var dismiss

    @State private var branch = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: branch) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isStarting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Branch", text: $branch,
                            prompt: project.productionBranch ?? "main",
                            keyboard: .asciiCapable, isTechnical: true)
                    }
                } footer: {
                    FeatureFooter(text: "Builds the latest commit on this branch. The production branch deploys to production; others deploy a preview.")
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Trigger Deployment")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isStarting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Deploy") { Task { await deploy() } }
                        .disabled(branch.trimmingCharacters(in: .whitespaces).isEmpty || branch.contains(where: { $0.isWhitespace }) || isStarting)
                }
            }
            .interactiveDismissDisabled(isStarting || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isStarting)
            .onAppear {
                if branch.isEmpty {
                    branch = project.source?.config?.productionBranch ?? project.productionBranch ?? "main"
                }
            }
        }
    }

    private func deploy() async {
        isStarting = true
        errorMessage = nil
        do {
            try await viewModel.triggerDeployment(branch: branch.trimmingCharacters(in: .whitespacesAndNewlines))
            ToastManager.shared.showSuccess("Deployment Started")
            HapticManager.notification(.success)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.notification(.error)
        }
        isStarting = false
    }
}
