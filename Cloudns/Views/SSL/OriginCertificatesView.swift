import Combine
import SwiftUI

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
        List {
            FeatureHintSection(
                summary: "Origin certificates secure the connection between Cloudflare and your server. They are trusted only by Cloudflare, not by browsers."
            )
            if let error = viewModel.errorMessage, !viewModel.certificates.isEmpty {
                PlanAwareErrorSection(message: error)
            }
            if !viewModel.certificates.isEmpty {
                Section(header: Text("Certificates (\(viewModel.certificates.count))")) {
                    ForEach(viewModel.certificates) { cert in
                        NavigationLink {
                            OriginCertificateDetailView(certificate: cert, privateKeyPEM: nil)
                        } label: {
                            OriginCertificateRow(certificate: cert)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ConfirmDeleteSwipeButton("Revoke") { pending.request(cert) }
                        }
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
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Origin Certificates")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.load(zoneId: zoneId) }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Certificates…",
            error: viewModel.certificates.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.certificates.isEmpty,
            empty: EmptyStateConfig(
                title: "No Origin Certificates",
                systemImage: AppSymbol.lockShield,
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
            systemImage: AppSymbol.lockShield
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
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.lockShield,
                    title: headerTitle,
                    badges: headerBadges
                )
                .cardListRow()
            }
            Section("Details") {
                CertificateHostsRows(label: "Hostnames", hosts: certificate.hostnames ?? [])
                if !certificate.typeLabel.isEmpty {
                    CertificateDetailRow(label: "Key Type", text: certificate.typeLabel, isTechnical: true)
                }
                if let validity = certificate.requestedValidity {
                    CertificateDetailRow(label: "Validity", value: {
                        Text(OriginCertificateCreateSheet.validityLabel(validity))
                            .font(.subheadline)
                            .displayValue()
                    })
                }
                CertificateExpiryRow(
                    expiryDate: certificate.expiryDate,
                    rawValue: certificate.expiresOn ?? ""
                )
                CertificateDetailRow(
                    label: "Certificate ID",
                    text: certificate.id,
                    isTechnical: true,
                    truncatesMiddle: true,
                    copyValue: certificate.id,
                    copyToast: "Certificate ID Copied"
                )
            }
            if let pem = certificate.certificate, !pem.isEmpty {
                pemSection(title: "Origin Certificate", text: pem, toast: "Certificate Copied", footer: nil)
            }
            if let privateKeyPEM {
                pemSection(
                    title: "Private Key",
                    text: privateKeyPEM,
                    toast: "Private Key Copied",
                    footer: "Copy and save the private key now. It is generated on this device and cannot be shown again."
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Origin Certificate")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pemSection(title: LocalizedStringKey, text: String, toast: LocalizedStringKey, footer: LocalizedStringKey?) -> some View {
        Section {
            ScrollView(.horizontal) {
                Text(verbatim: text)
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
                    .padding(.vertical, 2)
            }
            .frame(maxHeight: 180)
            FeatureButtonRow(
                title: "Copy", icon: AppSymbol.copy,
                trailing: { EmptyView() }
            ) {
                copyToClipboard(text, toast: toast)
            }
        } header: {
            Text(title)
        } footer: {
            if let footer {
                Label {
                    Text(footer)
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .font(.footnote)
                .foregroundStyle(StatusTone.warning.textColor)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct OriginCertificateCreateSheet: View {
    @ObservedObject var viewModel: OriginCertificatesViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = OriginCACreateDraft()
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var created: (cert: OriginCACertificate, key: String?)?

    var body: some View {
        NavigationStack {
            Group {
                if let created {
                    OriginCertificateDetailView(certificate: created.cert, privateKeyPEM: created.key)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }.fontWeight(.semibold)
                            }
                        }
                } else {
                    form
                }
            }
        }
        .interactiveDismissDisabled(isSaving || created?.key != nil)
        .savingOverlay(isPresented: isSaving)
    }

    private var form: some View {
        Form {
            Section(footer: FeatureFooter(text: "Separate with commas. Wildcards such as *.example.com are allowed.")) {
                LabeledFormField(
                    title: "Hostnames", text: $draft.hostnamesText,
                    prompt: "example.com, *.example.com", keyboard: .URL, isTechnical: true
                )
            }
            Section(header: Text("Private Key"), footer: FeatureFooter(text: draft.generateKey
                    ? "An ECC P-256 private key and CSR are generated on this device. The key is never sent to Cloudflare."
                    : "Paste a PEM certificate signing request created on your server.")) {
                Picker("Private Key", selection: $draft.generateKey) {
                    Text("Generate on Device").tag(true)
                    Text("Use My CSR").tag(false)
                }
                .pickerStyle(.segmented)
                if !draft.generateKey {
                    Picker("Key Type", selection: $draft.pastedRequestType) {
                        Text(verbatim: "RSA").tag("origin-rsa")
                        Text(verbatim: "ECC").tag("origin-ecc")
                    }
                    .selectableMenuValue()
                    TextEditor(text: $draft.pastedCSR)
                        .frame(minHeight: 120)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            Section("Validity") {
                Picker("Validity", selection: $draft.validity) {
                    ForEach(OriginCACreateDraft.validityOptions, id: \.self) { days in
                        Text(Self.validityLabel(days)).tag(days)
                    }
                }
                .selectableMenuValue()
            }
            PlanAwareErrorSection(message: errorMessage)
        }
        .keyboardDismissible()
        .navigationTitle("Create Certificate")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }.disabled(isSaving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) {
                    if isSaving { ProgressView() } else { Text("Create").fontWeight(.semibold) }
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
