import SwiftUI

// MARK: - WorkerSourceCodeView

// Apple HIG Compliant Cloudflare Worker ESM Module & Code Editor

struct WorkerSourceCodeView: View {
    @ObservedObject var parentViewModel: WorkerDetailViewModel
    let scriptName: String
    let modules: [WorkerModuleItem]
    let singleScriptContent: String

    @State private var selectedModule: WorkerModuleItem?
    @State private var currentCode: String = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Unsaved edits keyed by module name, so switching tabs does not lose changes.
    @State private var editedCodes: [String: String] = [:]
    /// Code as last deployed from this screen; overrides the stale snapshot
    /// in `modules` when the post-deploy refresh fails.
    @State private var deployedBaseline: [String: String] = [:]
    @State private var showingDeployConfirmation = false
    @State private var showingDiscardConfirmation = false
    @Environment(\.dismiss) private var dismiss

    init(
        parentViewModel: WorkerDetailViewModel,
        scriptName: String,
        modules: [WorkerModuleItem],
        singleScriptContent: String
    ) {
        self.parentViewModel = parentViewModel
        self.scriptName = scriptName
        self.modules = modules
        self.singleScriptContent = singleScriptContent

        let initialMod = modules.first(where: { $0.isMain }) ?? modules.first
        _selectedModule = State(initialValue: initialMod)
        _currentCode = State(initialValue: initialMod?.code ?? singleScriptContent)
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            if !modules.isEmpty {
                ToolPresetChips(
                    presets: modules.map(\.name),
                    selected: selectedModule?.name
                ) { name in
                    guard let module = modules.first(where: { $0.name == name }) else { return }
                    stashCurrentEdit()
                    selectedModule = module
                    currentCode = editedCodes[module.name] ?? module.code
                }
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.vertical, DesignTokens.Spacing.md)
                .background(DesignTokens.Colors.page)
                .disabled(isSaving)

                Divider()
            }

            TextEditor(text: $currentCode)
                .disabled(isSaving || !parentViewModel.canSaveScript)
                .font(DesignTokens.Typography.caption.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .scrollContentBackground(.hidden)
                .background(DesignTokens.Colors.card)
                .padding(DesignTokens.Spacing.grid)
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .keyboardDismissible()
        .navigationTitle(scriptName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(hasUnsavedEdits)
        .toolbar {
            if hasUnsavedEdits {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingDiscardConfirmation = true
                    } label: {
                        Label("Back", systemImage: AppSymbol.back)
                    }
                }
            }
        }
        .confirmationDialog("Discard Changes", isPresented: $showingDiscardConfirmation, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Unsaved changes will be lost.")
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    copyToClipboard(currentCode, toast: "Code Copied")
                } label: {
                    Image(systemName: AppSymbol.copy)
                }
                .accessibilityLabel("Copy Code")

                Button {
                    stashCurrentEdit()
                    if pendingEdits.isEmpty {
                        ToastManager.shared.show("No Changes to Deploy")
                    } else {
                        showingDeployConfirmation = true
                    }
                } label: {
                    if isSaving {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Deploy")
                    }
                }
                .disabled(isSaving || !parentViewModel.canSaveScript)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = saveBlockedMessage ?? errorMessage {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
                    Image(systemName: AppSymbol.warning)
                        .foregroundStyle(
                            errorMessage != nil && saveBlockedMessage == nil
                                ? StatusTone.error.textColor : Color.secondary
                        )
                        .accessibilityHidden(true)
                    Text(verbatim: message)
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(
                            errorMessage != nil && saveBlockedMessage == nil
                                ? StatusTone.error.textColor : Color.secondary
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.vertical, DesignTokens.Spacing.grid)
                .background(DesignTokens.Colors.card)
            }
        }
        .alert("Deploy to Production?", isPresented: $showingDeployConfirmation) {
            Button("Deploy", role: .destructive) {
                deploy()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                """
                The edited code of \(pendingEdits.keys.sorted().joined(separator: ", ")) will go live on \
                '\(scriptName)' immediately. Bindings and compatibility settings are kept.
                """
            )
        }
    }

    // MARK: - Helpers

    private func originalCode(for name: String) -> String? {
        deployedBaseline[name]
            ?? modules.first(where: { $0.name == name })?.code
            ?? (modules.isEmpty ? singleScriptContent : nil)
    }

    private var hasUnsavedEdits: Bool {
        // The current editor buffer counts too, not only stashed modules.
        let name = selectedModule?.name ?? parentViewModel.scriptResult?.mainModuleName
        if let name, originalCode(for: name) != currentCode { return true }
        return !pendingEdits.isEmpty
    }

    /// Modules whose code differs from what was loaded from Cloudflare.
    private var pendingEdits: [String: String] {
        editedCodes.filter { name, code in originalCode(for: name) != code }
    }

    private var saveBlockedMessage: String? {
        guard let result = parentViewModel.scriptResult else { return nil }
        if result.hasBinaryModules {
            return String(localized: "This Worker contains binary modules (e.g. WebAssembly) and cannot be saved from the app. Please deploy it with Wrangler.")
        }
        if !parentViewModel.canSaveScript {
            return String(localized: "Read Only")
        }
        return nil
    }

    private func stashCurrentEdit() {
        let name = selectedModule?.name ?? parentViewModel.scriptResult?.mainModuleName
        guard let name else { return }
        editedCodes[name] = currentCode
    }

    private func deploy() {
        guard !isSaving else { return }
        let edits = pendingEdits
        Task {
            isSaving = true
            errorMessage = nil
            do {
                try await parentViewModel.deployScript(editedModules: edits)
                // Deployed code is the new baseline even if the refresh below
                // fails; never reset the editor to the pre-deploy snapshot.
                for (name, code) in edits { deployedBaseline[name] = code }
                editedCodes.removeAll()
                await parentViewModel.fetchDetails()
                ToastManager.shared.showSuccess("Script Deployed")
                HapticManager.notification(.success)
            } catch {
                errorMessage = error.localizedDescription
                ToastManager.shared.showError("Deploy Failed")
                HapticManager.notification(.error)
            }
            isSaving = false
        }
    }
}
