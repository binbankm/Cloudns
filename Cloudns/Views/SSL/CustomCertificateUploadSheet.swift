import SwiftUI

// MARK: - CustomCertificateUploadSheet

// Custom certificates are Business+ (5 modern + 1 legacy). The private key only lives in this
// sheet's state and is sent once to Cloudflare; it is never stored or logged.

struct CustomCertificateUploadSheet: View {
    let zoneId: String
    @ObservedObject var viewModel: EdgeCertificatesViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var draft = CustomCertificateUploadDraft()
    @State private var errorMessage: String?
    @State private var isUploading = false
    @State private var showingDiscardConfirm = false
    private var hasChanges: Bool {
        !draft.certificate.isEmpty || !draft.privateKey.isEmpty
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                PlanAwareErrorSection(message: errorMessage)

                UnifiedCardSection(title: Text("Certificate (PEM)"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        TextEditor(text: $draft.certificate)
                            .scrollContentBackground(.hidden)
                            .accessibilityLabel(Text("Certificate (PEM)"))
                            .font(DesignTokens.Typography.caption.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    }
                }, footer: {
                    FeatureFooter(text: "Include the intermediate certificates after your certificate if you use the Force bundle method.")
                })

                UnifiedCardSection(title: Text("Private Key (PEM)"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        TextEditor(text: $draft.privateKey)
                            .scrollContentBackground(.hidden)
                            .accessibilityLabel(Text("Private Key (PEM)"))
                            .font(DesignTokens.Typography.caption.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    }
                }, footer: {
                    FeatureFooter(text: "The private key is sent once to Cloudflare and is never stored on this device.")
                })

                UnifiedCardSection {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Bundle Method", icon: AppSymbol.bundle,
                            selection: draft.bundleMethod,
                            options: [
                                FeatureOption(value: CustomCertificateUploadDraft.BundleMethod.ubiquitous, title: "Compatible (Ubiquitous)"),
                                FeatureOption(value: CustomCertificateUploadDraft.BundleMethod.optimal, title: "Modern (Optimal)"),
                                FeatureOption(value: CustomCertificateUploadDraft.BundleMethod.force, title: "User Defined (Force)")
                            ]
                        ) { draft.bundleMethod = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Legacy Client Support", icon: AppSymbol.history,
                            selection: draft.type,
                            options: [
                                FeatureOption(value: CustomCertificateUploadDraft.CertificateType.sniCustom, title: "Modern (SNI only)"),
                                FeatureOption(value: CustomCertificateUploadDraft.CertificateType.legacyCustom, title: "Legacy (non-SNI)")
                            ]
                        ) { draft.type = $0 }
                            .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(text: "Cloudflare recommends SNI only. Legacy support is for clients that do not send SNI.")
                }
            }
            .navigationTitle("Upload Custom Certificate")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissible()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { showingDiscardConfirm = true } else { dismiss() }
                    }.disabled(isUploading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isUploading {
                        ProgressView()
                    } else {
                        Button("Upload") { Task { await upload() } }
                            .disabled(draft.certificate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || draft.privateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isUploading || hasChanges)
            .savingOverlay(isPresented: isUploading)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    private func upload() async {
        if let message = draft.validationError {
            errorMessage = message
            return
        }
        isUploading = true
        errorMessage = await viewModel.uploadCustomCertificate(zoneId: zoneId, draft: draft)
        isUploading = false
        if errorMessage == nil {
            draft = CustomCertificateUploadDraft()
            ToastManager.shared.showSuccess("Custom Certificate Uploaded")
            HapticManager.notification(.success)
            dismiss()
        }
    }
}
