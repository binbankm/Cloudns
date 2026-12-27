import SwiftUI

// MARK: - PagesBuildConfigEditorView

// Apple HIG Compliant Cloudflare Pages Build & Deployment Settings Form

struct PagesBuildConfigEditorView: View {
    let accountId: String
    let project: PagesProject
    @ObservedObject var parentViewModel: PagesProjectDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var buildCommand: String = ""

    @State private var showingDiscardConfirm = false

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while the form differs from its initial values.
    private var hasUnsavedChanges: Bool { !isUnchanged }
    @State private var destinationDir: String = ""
    @State private var rootDir: String = ""
    @State private var productionBranch: String = ""

    @State private var isSaving = false
    @State private var errorMessage: String?

    private var isUnchanged: Bool {
        buildCommand.trimmingCharacters(in: .whitespaces) == (project.buildConfig?.buildCommand ?? "")
            && destinationDir.trimmingCharacters(in: .whitespaces) == (project.buildConfig?.destinationDir ?? "")
            && rootDir.trimmingCharacters(in: .whitespaces) == (project.buildConfig?.rootDir ?? "")
            && productionBranch.trimmingCharacters(in: .whitespaces) == (project.productionBranch ?? "main")
    }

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
            UnifiedCardPage {
                UnifiedCardSection(
                    title: Text("Build Settings"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            DeveloperStackedFormField(
                                title: "Build Command", text: $buildCommand,
                                prompt: "npm run build / hugo / next build", keyboard: .asciiCapable, isTechnical: true
                            )
                            .submitLabel(.done)
                            .focused($focusedField, equals: "command")
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Build Output Directory", text: $destinationDir,
                                prompt: "dist / public / .next", keyboard: .asciiCapable, isTechnical: true
                            )
                            .submitLabel(.done)
                            .focused($focusedField, equals: "output")
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Root Directory (Optional)", text: $rootDir,
                                prompt: "/", keyboard: .asciiCapable, isTechnical: true
                            )
                            .submitLabel(.done)
                            .focused($focusedField, equals: "root")
                        }
                    },
                    footer: {
                        FeatureFooter(
                            text: "Configure build commands and directories executed during automated deployment."
                        )
                    }
                )

                UnifiedCardSection(title: "Source Configuration") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Production Branch", text: $productionBranch,
                            prompt: "main / master", keyboard: .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.done)
                        .focused($focusedField, equals: "branch")
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Build Configuration")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            isSaving = true
                            errorMessage = nil
                            do {
                                let branch = productionBranch.trimmingCharacters(in: .whitespaces)
                                try await PagesService.shared.updatePagesProject(
                                    accountId: accountId,
                                    projectName: project.name,
                                    buildCommand: nil, destinationDir: nil, rootDir: nil,
                                    // Only send the branch when it changed; the
                                    // prefilled "main" may not be the real one.
                                    productionBranch: branch == (project.productionBranch ?? "main") ? nil : branch,
                                    // Whole build_config object, carrying the
                                    // web-analytics fields so saving build
                                    // settings cannot clear them. Empty strings
                                    // clear a field; omitting it would keep it.
                                    buildConfig: PagesBuildConfig(
                                        buildCommand: buildCommand.trimmingCharacters(in: .whitespaces),
                                        destinationDir: destinationDir.trimmingCharacters(in: .whitespaces),
                                        rootDir: rootDir.trimmingCharacters(in: .whitespaces),
                                        webAnalyticsTag: project.buildConfig?.webAnalyticsTag,
                                        webAnalyticsToken: project.buildConfig?.webAnalyticsToken
                                    )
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
                    .disabled(isSaving || isUnchanged || productionBranch.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .savingOverlay(isPresented: isSaving)
        }
    }
}
