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

    var body: some View {
        NavigationStack {
            Form {
                FeatureHintSection(
                    summary: "Paste a PEM certificate and private key to serve a custom certificate from Cloudflare's edge."
                )

                Section {
                    TextEditor(text: $draft.certificate)
                        .font(.caption.monospaced())
                        .frame(minHeight: 120)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Certificate (PEM)")
                } footer: {
                    FeatureFooter(text: "Include the intermediate certificates after your certificate if you use the Force bundle method.")
                }

                Section {
                    TextEditor(text: $draft.privateKey)
                        .font(.caption.monospaced())
                        .frame(minHeight: 120)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Private Key (PEM)")
                } footer: {
                    FeatureFooter(text: "The private key is sent once to Cloudflare and is never stored on this device.")
                }

                Section {
                    Picker("Bundle Method", selection: $draft.bundleMethod) {
                        Text("Compatible (Ubiquitous)").tag(CustomCertificateUploadDraft.BundleMethod.ubiquitous)
                        Text("Modern (Optimal)").tag(CustomCertificateUploadDraft.BundleMethod.optimal)
                        Text("User Defined (Force)").tag(CustomCertificateUploadDraft.BundleMethod.force)
                    }
                    .selectableMenuValue()
                    Picker("Legacy Client Support", selection: $draft.type) {
                        Text("Modern (SNI only)").tag(CustomCertificateUploadDraft.CertificateType.sniCustom)
                        Text("Legacy (non-SNI)").tag(CustomCertificateUploadDraft.CertificateType.legacyCustom)
                    }
                    .selectableMenuValue()
                } footer: {
                    FeatureFooter(text: "Cloudflare recommends SNI only. Legacy support is for clients that do not send SNI.")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .navigationTitle("Upload Custom Certificate")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissible()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isUploading {
                        ProgressView()
                    } else {
                        Button("Upload") { Task { await upload() } }
                    }
                }
            }
            .interactiveDismissDisabled(isUploading)
            .savingOverlay(isPresented: isUploading)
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
