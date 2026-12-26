import SwiftUI

// MARK: - PagesBuildConfigEditorView

// Apple HIG Compliant Cloudflare Pages Build & Deployment Settings Form

struct PagesBuildConfigEditorView: View {
    let accountId: String
    let project: PagesProject
    @ObservedObject var parentViewModel: PagesProjectDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var buildCommand: String = ""
    @State private var destinationDir: String = ""
    @State private var rootDir: String = ""
    @State private var productionBranch: String = ""

    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focusedField: String?

    init(accountId: String, project: PagesProject, parentViewModel: PagesProjectDetailViewModel) {
        self.accountId = accountId
        self.project = project
        self.parentViewModel = parentViewModel
        _buildCommand = State(initialValue: project.buildConfig?.buildCommand ?? "")
        _destinationDir = State(initialValue: project.buildConfig?.destinationDir ?? "")
        _rootDir = State(initialValue: project.buildConfig?.rootDir ?? "")
        _productionBranch = State(initialValue: project.productionBranch ?? "main")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text("Build Settings"),
                    footer: FeatureFooter(
                        text: "Configure build commands and directories executed during automated deployment."
                    )
                ) {
                    LabeledFormField(
                        title: "Build Command", text: $buildCommand,
                        prompt: "npm run build / hugo / next build", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: "command")
                    LabeledFormField(
                        title: "Build Output Directory", text: $destinationDir,
                        prompt: "dist / public / .next", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: "output")
                    LabeledFormField(
                        title: "Root Directory (Optional)", text: $rootDir,
                        prompt: "/", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: "root")
                }

                Section(header: Text("Source Configuration")) {
                    LabeledFormField(
                        title: "Production Branch", text: $productionBranch,
                        prompt: "main / master", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: "branch")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Build Configuration")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            isSaving = true
                            errorMessage = nil
                            do {
                                try await PagesService.shared.updatePagesProject(
                                    accountId: accountId,
                                    projectName: project.name,
                                    // Empty strings are sent as-is so clearing a field
                                    // actually clears it; nil omitted the field and the
                                    // old value silently survived a "saved" toast.
                                    buildCommand: buildCommand.trimmingCharacters(in: .whitespaces),
                                    destinationDir: destinationDir.trimmingCharacters(in: .whitespaces),
                                    rootDir: rootDir.trimmingCharacters(in: .whitespaces),
                                    productionBranch: productionBranch.trimmingCharacters(in: .whitespaces)
                                )
                                ToastManager.shared.showSuccess("Configuration Saved")
                                HapticManager.notification(.success)
                                await parentViewModel.fetchProjectDetails()
                                dismiss()
                            } catch {
                                HapticManager.notification(.error)
                                errorMessage = error.localizedDescription
                            }
                            isSaving = false
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving || productionBranch.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
