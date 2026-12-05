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
    @State private var showingDeployConfirmation = false
    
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
        VStack(spacing: 0) {
            if !modules.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(modules) { module in
                            Button {
                                stashCurrentEdit()
                                selectedModule = module
                                currentCode = editedCodes[module.name] ?? module.code
                                HapticManager.selection()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: module.isMain ? "star.fill" : "doc.text")
                                        .font(.caption2)
                                    Text(module.name)
                                        .font(.caption.monospaced())
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(selectedModule?.id == module.id ? Color.accentColor : Color(uiColor: .secondarySystemFill))
                                .foregroundStyle(selectedModule?.id == module.id ? .white : .primary)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(Color(uiColor: .secondarySystemBackground))
                
                Divider()
            }
            
            TextEditor(text: $currentCode)
                .font(.caption.monospaced())
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .systemBackground))
                .padding(8)
        }
        .navigationTitle(scriptName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 8) {
                    Button {
                        copyToClipboard(currentCode, toast: "Code Copied")
                    } label: {
                        Image(systemName: "doc.on.doc")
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
                            Text("Save")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .disabled(isSaving || !parentViewModel.canSaveScript)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let message = saveBlockedMessage ?? errorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(errorMessage != nil && saveBlockedMessage == nil ? Color.red : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .secondarySystemBackground))
            }
        }
        .alert("Deploy to Production?", isPresented: $showingDeployConfirmation) {
            Button("Deploy", role: .destructive) {
                deploy()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The edited code of \(pendingEdits.keys.sorted().joined(separator: ", ")) will go live on '\(scriptName)' immediately. Bindings and compatibility settings are kept.")
        }
    }
    
    // MARK: - Helpers
    
    /// Modules whose code differs from what was loaded from Cloudflare.
    private var pendingEdits: [String: String] {
        editedCodes.filter { name, code in
            modules.first(where: { $0.name == name })?.code != code
        }
    }
    
    private var saveBlockedMessage: String? {
        guard let result = parentViewModel.scriptResult else { return nil }
        if result.hasBinaryModules {
            return String(localized: "This Worker contains binary modules (e.g. WebAssembly) and cannot be saved from the app. Please deploy it with Wrangler.")
        }
        return nil
    }
    
    private func stashCurrentEdit() {
        let name = selectedModule?.name ?? parentViewModel.scriptResult?.mainModuleName
        guard let name else { return }
        editedCodes[name] = currentCode
    }
    
    private func deploy() {
        let edits = pendingEdits
        Task {
            isSaving = true
            errorMessage = nil
            do {
                try await parentViewModel.deployScript(editedModules: edits)
                editedCodes.removeAll()
                ToastManager.shared.showSuccess("Script Deployed", icon: "arrow.up.circle.fill")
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
