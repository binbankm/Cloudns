import Combine
import SwiftUI
import UniformTypeIdentifiers

// MARK: - OriginCertificatesView

// Origin CA certificates for the zone: list, create (key + CSR generated on the device, or a pasted CSR), revoke.
// Available on every plan. Docs: Origin CA (`/certificates`).

@MainActor
final class OriginCertificatesViewModel: ObservableObject {
    @Published var certificates: [OriginCACertificate] = []
    @Published var isLoading = false
    @Published var hasFetchedData = false
    @Published var errorMessage: String?

    private let service: OriginCAServiceProtocol

    init(service: OriginCAServiceProtocol = OriginCAService.shared) {
        self.service = service
    }

    func load(zoneId: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            certificates = try await service.list(zoneId: zoneId)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        hasFetchedData = true
    }

    /// Revokes first; the row is removed only after Cloudflare confirms.
    func revoke(_ cert: OriginCACertificate) async -> Bool {
        do {
            try await service.revoke(id: cert.id)
            certificates.removeAll { $0.id == cert.id }
            return true
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.notification(.error)
            return false
        }
    }

    func create(_ draft: OriginCACreateDraft) async throws -> (OriginCACertificate, privateKeyPEM: String?) {
        let csr: String
        let key: String?
        if draft.generateKey {
            let output = try OriginCSRBuilder.make(commonName: draft.hostnames.first ?? "")
            csr = output.csrPEM
            key = output.privateKeyPEM
        } else {
            csr = draft.pastedCSR.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
            key = nil
        }
        let cert = try await service.create(body: draft.body(csr: csr, requestType: draft.requestType))
        certificates.insert(cert, at: 0)
        return (cert, key)
    }
}

struct OriginCertificatesView: View {
    let zoneId: String

    @StateObject private var viewModel = OriginCertificatesViewModel()
    @State private var showingCreate = false
    @State private var pending = PendingDeletion<OriginCACertificate>()

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load(zoneId: zoneId) }) {
            if !viewModel.certificates.isEmpty {
                FeatureHintSection(
                    summary: LocalizedStringKey("Origin certificates secure the connection between Cloudflare and your server."
                        + " They are trusted only by Cloudflare, not by browsers.")
                )
            }
            if let error = viewModel.errorMessage, !viewModel.certificates.isEmpty {
                PlanAwareErrorSection(message: error)
            }
            if !viewModel.certificates.isEmpty {
                UnifiedCardSection(title: Text("Certificates (\(viewModel.certificates.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.certificates.enumerated()), id: \.element.id) { index, cert in
                            NavigationLink {
                                OriginCertificateDetailView(certificate: cert, privateKeyPEM: nil)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    OriginCertificateRow(certificate: cert)
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            .accessibilityAction(named: Text("Revoke")) { pending.request(cert) }
                            .contextMenu {
                                Button {
                                    copyToClipboard((cert.hostnames ?? []).joined(separator: ", "), toast: "Certificate Hosts Copied")
                                } label: {
                                    Label("Copy Hosts", systemImage: AppSymbol.copy)
                                }
                                Button {
                                    copyToClipboard(cert.id, toast: "Certificate ID Copied")
                                } label: {
                                    Label("Copy Certificate ID", systemImage: AppSymbol.copy)
                                }
                                Button(role: .destructive) {
                                    pending.request(cert)
                                } label: {
                                    Label("Revoke", systemImage: AppSymbol.delete)
                                }
                            }
                            if index < viewModel.certificates.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Origin Certificates")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Certificates…",
            error: viewModel.certificates.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.certificates.isEmpty,
            empty: EmptyStateConfig(
                title: "No Origin Certificates",
                systemImage: AppSymbol.originCertificate,
                description: "Create a free certificate to encrypt traffic between Cloudflare and your origin server.",
                actionTitle: "Create Certificate",
                action: { showingCreate = true }
            ),
            onRetry: { Task { await viewModel.load(zoneId: zoneId) } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingCreate = true } label: { Image(systemName: AppSymbol.add) }
                    .accessibilityLabel("Create Certificate")
            }
        }
        .sheet(isPresented: $showingCreate) {
            OriginCertificateCreateSheet(viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Revoke Certificate", isPresented: $pending.isPresented, titleVisibility: .visible) {
            Button("Revoke", role: .destructive) {
                guard let cert = pending.confirm() else { return }
                Task {
                    if await viewModel.revoke(cert) {
                        ToastManager.shared.showSuccess("Certificate Revoked")
                    }
                }
            }
            Button("Cancel", role: .cancel) { pending.cancel() }
        } message: {
            Text("Servers still using this certificate will fail Full (strict) SSL checks.")
        }
        .task {
            if !viewModel.hasFetchedData { await viewModel.load(zoneId: zoneId) }
        }
    }
}

private struct OriginCertificateRow: View {
    let certificate: OriginCACertificate

    /// First hostname as the title (the detail page lists every hostname, one per row);
    /// joining them all here wraps into a comma-separated block that hides the expiry.
    private var title: String {
        certificate.hostnames?.first ?? certificate.id
    }

    private var subtitle: Text? {
        var parts: [String] = []
        if let extraHosts = certificate.hostnames?.count, extraHosts > 1 {
            parts.append("+\(extraHosts - 1)")
        }
        if !certificate.typeLabel.isEmpty {
            parts.append(certificate.typeLabel)
        }
        if let date = certificate.expiryDate {
            parts.append(String(localized: "Expires \(date.displayFormatted(date: .abbreviated, time: .omitted))"))
        }
        return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · "))
    }

    /// Days-left badge only when expiry is near: origin certificates commonly run
    /// 15 years, and a permanent "5475 Days Remaining" capsule would just be noise.
    /// The detail page always shows the remaining days.
    private var nearExpiryDate: Date? {
        guard let date = certificate.expiryDate,
              date.timeIntervalSinceNow <= 90 * 86_400 else { return nil }
        return date
    }

    var body: some View {
        IconListRow(
            title: Text(verbatim: title),
            subtitle: subtitle,
            systemImage: AppSymbol.originCertificate
        ) {
            if let nearExpiryDate {
                CertificateExpiryBadge(expiryDate: nearExpiryDate)
            }
        }
    }
}

struct OriginCertificateDetailView: View {
    let certificate: OriginCACertificate
    /// Only available right after creation; Cloudflare never stores or returns the private key.
    let privateKeyPEM: String?

    /// First hostname only; every hostname gets its own copyable row in Details below,
    /// instead of one comma-joined title wrapping over several lines.
    private var headerTitle: String {
        certificate.hostnames?.first ?? certificate.id
    }

    private var headerBadges: [HeaderBadge] {
        certificate.typeLabel.isEmpty
            ? []
            : [HeaderBadge(verbatim: certificate.typeLabel, style: .neutral)]
    }

    var body: some View {
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.originCertificate,
                title: headerTitle,
                badges: headerBadges
            )
            UnifiedCardSection(title: "Details") {
                UnifiedCardGroup {
                    CertificateHostsRows(label: "Hostnames", hosts: certificate.hostnames ?? [])
                        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                        .padding(.top, DesignTokens.Spacing.lg)
                        .padding(.bottom, DesignTokens.Spacing.md)
                    UnifiedCardDivider()
                    if let validity = certificate.requestedValidity {
                        CertificateDetailRow(label: "Validity", value: {
                            Text(OriginCertificateCreateSheet.validityLabel(validity))
                                .font(DesignTokens.Typography.subheadline)
                                .displayValue()
                        })
                        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                        .padding(.vertical, DesignTokens.Spacing.md)
                        UnifiedCardDivider()
                    }
                    CertificateExpiryRow(
                        expiryDate: certificate.expiryDate,
                        rawValue: certificate.expiresOn ?? ""
                    )
                    .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                    .padding(.vertical, DesignTokens.Spacing.md)
                    UnifiedCardDivider()
                    CertificateDetailRow(
                        label: "Certificate ID",
                        text: certificate.id,
                        isTechnical: true,
                        truncatesMiddle: true,
                        copyValue: certificate.id,
                        copyToast: "Certificate ID Copied"
                    )
                    .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                    .padding(.bottom, DesignTokens.Spacing.lg)
                }
            }
            if let pem = certificate.certificate, !pem.isEmpty {
                PEMExportSection(
                    title: "Origin Certificate", text: pem, toast: "Certificate Copied",
                    filename: exportFilename(suffix: "certificate"), footer: nil
                )
            }
            if let privateKeyPEM {
                PEMExportSection(
                    title: "Private Key",
                    text: privateKeyPEM,
                    toast: "Private Key Copied",
                    filename: exportFilename(suffix: "private-key"),
                    footer: LocalizedStringKey("Save the private key now: it is generated on this device "
                        + "and cannot be shown again. Anyone with this key can impersonate your server, "
                        + "so export it only to a secure location and never share it.")
                )
            }
        }
        .navigationTitle("Origin Certificate")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// `example.com-private-key.pem`; wildcards and other unsafe characters are flattened.
    private func exportFilename(suffix: String) -> String {
        let host = (certificate.hostnames?.first ?? "origin")
            .replacingOccurrences(of: "*.", with: "wildcard.")
        let safe = host.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" ? Character($0) : "-" }
        return "\(String(safe))-\(suffix).pem"
    }
}

/// A PEM block (certificate or private key) with copy, share and save-to-Files export.
/// The text is shared/exported in memory only — no copy is written to a temporary file.
private struct PEMExportSection: View {
    let title: LocalizedStringKey
    let text: String
    let toast: LocalizedStringKey
    let filename: String
    let footer: LocalizedStringKey?
    @State private var showingFileExporter = false
    @State private var showsPEM = false

    var body: some View {
        UnifiedCardSection(title: Text(title), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                FeatureButtonRow(
                    title: "Copy", icon: AppSymbol.copy,
                    trailing: { EmptyView() }
                ) {
                    copyToClipboard(text, toast: toast)
                }
                UnifiedCardDivider()
                ShareLink(item: text) {
                    IconListRow("Share", systemImage: AppSymbol.share)
                        .unifiedCardRow()
                }
                .buttonStyle(.plain)
                UnifiedCardDivider()
                FeatureButtonRow(
                    title: "Save to Files", icon: AppSymbol.saveToFiles,
                    trailing: { EmptyView() }
                ) {
                    showingFileExporter = true
                }
                UnifiedCardDivider()
                DisclosureGroup(isExpanded: $showsPEM) {
                    Text(verbatim: text)
                        .font(DesignTokens.Typography.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, DesignTokens.Spacing.md)
                } label: {
                    FeatureRowLabel(title: "PEM", icon: AppSymbol.fileText)
                }
                .unifiedCardRow()
            }
        }, footer: {
            if let footer {
                Label {
                    Text(footer)
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(StatusTone.warning.textColor)
                .fixedSize(horizontal: false, vertical: true)
            }
        })
        .fileExporter(
            isPresented: $showingFileExporter,
            document: PEMDocument(text: text),
            contentType: UTType(filenameExtension: "pem") ?? .plainText,
            defaultFilename: filename
        ) { result in
            switch result {
            case .success:
                ToastManager.shared.showSuccess("Saved")
                HapticManager.notification(.success)
            case .failure:
                ToastManager.shared.showError("Failed to Save File")
                HapticManager.notification(.error)
            }
        }
    }
}

/// In-memory PEM file for `fileExporter`, so a private key never lands in a temp file first.
private struct PEMDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    let text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = "" }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct OriginCertificateCreateSheet: View {
    @ObservedObject var viewModel: OriginCertificatesViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OriginCACreateDraft()
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var created: (cert: OriginCACertificate, key: String?)?
    @State private var showingKeyDoneConfirm = false
    @State private var showingDiscardConfirm = false
    private var hasChanges: Bool {
        !draft.hostnamesText.isEmpty || !draft.pastedCSR.isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if let created {
                    OriginCertificateDetailView(certificate: created.cert, privateKeyPEM: created.key)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    if created.key != nil { showingKeyDoneConfirm = true } else { dismiss() }
                                }.fontWeight(DesignTokens.Weight.semibold)
                            }
                        }
                } else {
                    form
                }
            }
        }
        .interactiveDismissDisabled(isSaving || created?.key != nil || (created == nil && hasChanges))
        .savingOverlay(isPresented: isSaving)
        .confirmationDialog("Private Key", isPresented: $showingKeyDoneConfirm, titleVisibility: .visible) {
            Button("Done", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Copy and save the private key now. It is generated on this device and cannot be shown again.")
        }
        .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private var form: some View {
        UnifiedCardPage {
            PlanAwareErrorSection(message: errorMessage)
            UnifiedCardSection {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Hostnames", text: $draft.hostnamesText,
                        prompt: "example.com, *.example.com", keyboard: .URL, isTechnical: true
                    )
                }
            } footer: {
                FeatureFooter(text: "Separate with commas. Wildcards such as *.example.com are allowed.")
            }
            UnifiedCardSection(title: Text("Private Key"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    Picker("Private Key", selection: $draft.generateKey) {
                        Text("Generate on Device").tag(true)
                        Text("Use My CSR").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .unifiedCardRow()
                    if !draft.generateKey {
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Key Type", icon: AppSymbol.key,
                            selection: draft.pastedRequestType,
                            options: [
                                FeatureOption(value: "origin-rsa", verbatim: "RSA"),
                                FeatureOption(value: "origin-ecc", verbatim: "ECC")
                            ]
                        ) { draft.pastedRequestType = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        TextEditor(text: $draft.pastedCSR)
                            .scrollContentBackground(.hidden)
                            .accessibilityLabel(Text("Use My CSR"))
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .font(DesignTokens.Typography.caption.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    }
                }
            }, footer: {
                FeatureFooter(text: draft.generateKey
                    ? "An ECC P-256 private key and CSR are generated on this device. The key is never sent to Cloudflare."
                    : "Paste a PEM certificate signing request created on your server.")
            })
            UnifiedCardGroup {
                DropdownMenuRow(
                    title: "Validity", icon: AppSymbol.calendar,
                    selection: draft.validity,
                    options: OriginCACreateDraft.validityOptions.map {
                        FeatureOption(value: $0, title: Self.validityLabel($0))
                    }
                ) { draft.validity = $0 }
                    .unifiedCardRow()
            }
        }
        .keyboardDismissible()
        .navigationTitle("Create Certificate")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if hasChanges { showingDiscardConfirm = true } else { dismiss() }
                }.disabled(isSaving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    if isSaving { ProgressView() } else { Text("Create").fontWeight(DesignTokens.Weight.semibold) }
                }
                .disabled(!draft.isValid || isSaving)
            }
        }
    }

    static func validityLabel(_ days: Int) -> LocalizedStringKey {
        switch days {
        case 7: return "7 days"
        case 30: return "30 days"
        case 90: return "90 days"
        case 365: return "1 year"
        case 730: return "2 years"
        case 1095: return "3 years"
        default: return "15 years"
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                let result = try await viewModel.create(draft)
                ToastManager.shared.showSuccess("Certificate Created")
                created = (result.0, result.privateKeyPEM)
            } catch {
                HapticManager.notification(.error)
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
