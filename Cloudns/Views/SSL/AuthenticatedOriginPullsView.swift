import Combine
import SwiftUI

// MARK: - Authenticated Origin Pulls

//
// Three levels, each documented as available on Free, Pro, Business and Enterprise
// (developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/, checked 2026-12-26):
// - Global: Cloudflare's shared certificate, zone setting `tls_client_auth` (on/off).
// - Zone-level: your own certificate, `zones/{zone_id}/origin_tls_client_auth` (+ `/settings` enabled).
// - Per-hostname: `…/origin_tls_client_auth/hostnames` and `…/hostnames/certificates`.
// All endpoints list "API Email + API Key". Requires SSL mode Full or stricter.

enum OriginPullsEndpoints {
    static func globalSetting(_ zoneId: String) -> String { "zones/\(zoneId)/settings/tls_client_auth" }
    static func zoneSettings(_ zoneId: String) -> String { "zones/\(zoneId)/origin_tls_client_auth/settings" }
    static func zoneCertificates(_ zoneId: String) -> String { "zones/\(zoneId)/origin_tls_client_auth" }
    static func hostnames(_ zoneId: String) -> String { "zones/\(zoneId)/origin_tls_client_auth/hostnames" }
    static func hostnameCertificates(_ zoneId: String) -> String { "zones/\(zoneId)/origin_tls_client_auth/hostnames/certificates" }

    /// Body for `PUT …/hostnames`: `enabled: null` removes the association (official API reference).
    static func associationBody(hostname: String, certificateId: String, enabled: Bool?) -> JSONValue {
        .object(["config": .array([.object([
            "hostname": .string(hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()),
            "cert_id": .string(certificateId),
            "enabled": enabled.map(JSONValue.bool) ?? .null
        ])])])
    }
}

// MARK: Specs

extension ZoneResourceSpecs {
    private static func certificateFields() -> [ResourceField] {
        [
            ResourceField(path: "certificate", title: "Certificate", kind: .multiline, isRequired: true,
                          footnote: "PEM, starting with -----BEGIN CERTIFICATE-----."),
            ResourceField(path: "private_key", title: "Private Key", kind: .multiline, isRequired: true,
                          footnote: "Sent to Cloudflare once and never shown again.")
        ]
    }

    static func certificateSubtitle(_ item: JSONValue) -> String? {
        let parts = [item.text(at: "status"), item.text(at: "expires_on").map { String($0.prefix(10)) }]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? nil : text
    }

    static func certificateDetails(_ item: JSONValue) -> [(String, String)] {
        [("ID", "id"), ("Status", "status"), ("Issuer", "issuer"), ("Serial Number", "serial_number"),
         ("Expires", "expires_on"), ("Uploaded", "uploaded_on")]
            .compactMap { title, path in item.text(at: path).map { (title, $0) } }
    }

    /// Zone-level client certificates: list (paginated), upload `certificate` + `private_key`, delete.
    static func originPullCertificates(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) -> ResourceSpec {
        let base = OriginPullsEndpoints.zoneCertificates(zoneId)
        return ResourceSpec(
            title: "Authenticated Origin Pulls",
            itemTitle: "Certificate",
            icon: AppIcon.originPulls.symbol,
            hintSummary: "Cloudflare presents a client certificate to your origin, so the origin can refuse requests that don't come through Cloudflare.",
            hintDetail: "Requires SSL/TLS mode Full or Full (strict). Your origin must be set up to verify the certificate.",
            docsURL: URL(string: "https://developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/"),
            emptyTitle: "No Zone Certificates",
            emptyDescription: "Upload your own client certificate to use it instead of Cloudflare's shared certificate.",
            fields: certificateFields(),
            rowTitle: { $0.text(at: "issuer") ?? $0.text(at: "id") ?? "—" },
            rowSubtitle: certificateSubtitle,
            detailRows: certificateDetails,
            api: ResourceAPI(
                list: { try await client.listAllPages(base, perPage: 50) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }

    /// Per-hostname client certificates (10 per zone, official limit).
    static func originPullHostnameCertificates(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) -> ResourceSpec {
        let base = OriginPullsEndpoints.hostnameCertificates(zoneId)
        return ResourceSpec(
            title: "Per-Hostname",
            itemTitle: "Certificate",
            icon: AppIcon.originPulls.symbol,
            hintSummary: "Use a different client certificate for specific hostnames. It takes priority over the zone and global certificates.",
            docsURL: URL(string: "https://developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/set-up/per-hostname/"),
            notice: "Cloudflare allows 10 hostname certificates per zone and 100 hostnames per certificate.",
            emptyTitle: "No Hostname Certificates",
            fields: certificateFields(),
            rowTitle: { $0.text(at: "issuer") ?? $0.text(at: "id") ?? "—" },
            rowSubtitle: certificateSubtitle,
            detailRows: certificateDetails,
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Switches

@MainActor
final class OriginPullsSettingsViewModel: BaseLoadableViewModel {
    let zoneId: String
    /// `nil` = could not be read (shown as Unknown, never written over).
    @Published var globalOn: Bool?
    @Published var zoneOn: Bool?
    private let client: CloudflareJSONClientProtocol

    init(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) {
        self.zoneId = zoneId
        self.client = client
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            // Each switch reads independently; a failure leaves that switch
            // Unknown (never a guessed on/off) and is reported, not swallowed.
            var firstError: Error?
            do {
                let global = try await self.client.get(OriginPullsEndpoints.globalSetting(self.zoneId))
                self.globalOn = global?.text(at: "value").map { $0 == "on" }
            } catch { firstError = error }
            do {
                let zone = try await self.client.get(OriginPullsEndpoints.zoneSettings(self.zoneId))
                self.zoneOn = zone?["enabled"]?.boolValue
            } catch { if firstError == nil { firstError = error } }
            if let firstError { self.reportActionError(firstError) }
        }
    }

    func setGlobal(_ isOn: Bool) async {
        let previous = globalOn
        globalOn = isOn
        do {
            try await client.send(OriginPullsEndpoints.globalSetting(zoneId), method: "PATCH",
                                  body: .object(["value": .string(isOn ? "on" : "off")]))
        } catch {
            globalOn = previous
            reportActionError(error)
        }
    }

    func setZone(_ isOn: Bool) async {
        let previous = zoneOn
        zoneOn = isOn
        do {
            try await client.send(OriginPullsEndpoints.zoneSettings(zoneId), method: "PUT", body: .object(["enabled": .bool(isOn)]))
        } catch {
            zoneOn = previous
            reportActionError(error)
        }
    }

    /// Associates (`enabled` true/false) or removes (`nil`) a hostname certificate. Returns an error message.
    func setAssociation(hostname: String, certificateId: String, enabled: Bool?) async -> String? {
        do {
            let body = OriginPullsEndpoints.associationBody(hostname: hostname, certificateId: certificateId, enabled: enabled)
            try await client.send(OriginPullsEndpoints.hostnames(zoneId), method: "PUT", body: body)
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}

/// The global and zone-level switches above the zone certificate list.
struct OriginPullsSwitchesSection: View {
    @StateObject private var viewModel: OriginPullsSettingsViewModel

    init(zoneId: String) {
        _viewModel = StateObject(wrappedValue: OriginPullsSettingsViewModel(zoneId: zoneId))
    }

    var body: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                toggle("Cloudflare Certificate", icon: AppSymbol.certificate, value: viewModel.globalOn) { isOn in
                    Task { await viewModel.setGlobal(isOn) }
                }
                UnifiedCardDivider()
                toggle("Zone Certificate", icon: AppSymbol.key, value: viewModel.zoneOn) { isOn in
                    Task { await viewModel.setZone(isOn) }
                }
                UnifiedCardDivider()
                FeatureLinkRow(title: "Per-Hostname", icon: AppSymbol.globeAmericas) {
                    OriginPullsHostnamesView(viewModel: viewModel)
                }
            }
        } footer: {
            FeatureFooter(text: "The Cloudflare certificate is shared by all customers. A zone certificate you upload takes priority over it.")
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    @ViewBuilder
    private func toggle(_ title: LocalizedStringKey, icon: String, value: Bool?, onChange: @escaping (Bool) -> Void) -> some View {
        if let value {
            FeatureToggleRow(title: title, icon: icon, settingId: nil, zoneId: viewModel.zoneId,
                             isOn: value, isReady: !viewModel.isLoading, onChange: onChange)
        } else {
            LabeledContent {
                Text(viewModel.hasFetchedData ? "Unknown" : "Loading…")
                    .displayValue()
            } label: {
                FeatureRowLabel(title: title, icon: icon)
            }
            .unifiedCardRow()
        }
    }
}

// MARK: - Pages

struct AuthenticatedOriginPullsView: View {
    let zoneId: String

    var body: some View {
        ResourceListView(spec: ZoneResourceSpecs.originPullCertificates(zoneId: zoneId)) {
            OriginPullsSwitchesSection(zoneId: zoneId)
        }
    }
}

struct OriginPullsHostnamesView: View {
    @ObservedObject var viewModel: OriginPullsSettingsViewModel
    @State private var showsAssociation = false

    var body: some View {
        ResourceListView(spec: ZoneResourceSpecs.originPullHostnameCertificates(zoneId: viewModel.zoneId)) {
            UnifiedCardSection {
                UnifiedCardGroup {
                    FeatureButtonRow(
                        title: "Associate Hostname", icon: AppSymbol.link,
                        trailing: { EmptyView() }
                    ) {
                        showsAssociation = true
                    }
                }
            } footer: {
                FeatureFooter(text: "Upload a certificate first, then associate it with a hostname on this domain.")
            }
        }
        .sheet(isPresented: $showsAssociation) {
            OriginPullsAssociationSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
    }
}

/// Associates a hostname with an uploaded hostname certificate, or removes the association.
struct OriginPullsAssociationSheet: View {
    @ObservedObject var viewModel: OriginPullsSettingsViewModel
    @State private var hostname = ""
    @State private var certificateId = ""
    @State private var enabled = true
    @State private var certificates: [ResourceChoice] = []
    @State private var errorMessage: String?
    @State private var loadError: String?
    @State private var isSaving = false
    @State private var isLoadingCertificates = true
    @State private var showingRemoveConfirm = false
    @State private var showingDiscardConfirm = false
    @Environment(\.dismiss) private var dismiss

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks first
    /// while the form differs from its initial values. The certificate is
    /// auto-selected once loaded, so it only counts once changed from that.
    private var hasUnsavedChanges: Bool {
        !hostname.isEmpty || !enabled
            || (certificates.isEmpty ? !certificateId.isEmpty
                : certificateId != certificates.first?.value)
    }

    private var isValid: Bool {
        let host = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        return !host.isEmpty && !host.contains(" ") && host.contains(".")
            && !host.contains("/") && !host.contains(":") && !certificateId.isEmpty
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Hostname", icon: AppSymbol.domain,
                        text: $hostname, prompt: "app.example.com", isTechnical: true
                    )
                    UnifiedCardDivider()
                    if isLoadingCertificates {
                        HStack(spacing: DesignTokens.Spacing.lg) {
                            ProgressView()
                            Text("Loading…").foregroundStyle(.secondary)
                        }
                        .unifiedCardRow()
                    } else if let loadError {
                        PlanAwareErrorSection.Row(message: loadError)
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Retry", icon: AppSymbol.sync, trailing: { EmptyView() }) {
                            Task { await loadCertificates() }
                        }
                    } else if certificates.isEmpty {
                        LabeledFormField(
                            title: "Certificate ID", icon: AppSymbol.certificate,
                            text: $certificateId, isTechnical: true
                        )
                    } else {
                        DropdownMenuRow(
                            title: "Certificate", icon: AppSymbol.certificate,
                            selection: certificateId,
                            options: certificates.map { FeatureOption(choice: $0) }
                        ) { certificateId = $0 }
                            .unifiedCardRow()
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Enable", icon: AppSymbol.originPull,
                        settingId: nil,
                        isOn: $enabled.wrappedValue
                    ) { $enabled.wrappedValue = $0 }
                }
                UnifiedCardGroup {
                    FeatureDestructiveRow(
                        title: "Remove Association", icon: AppSymbol.delete,
                        isRunning: isSaving
                    ) {
                        showingRemoveConfirm = true
                    }
                    .disabled(!isValid || isSaving)
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .navigationTitle("Associate Hostname")
            .keyboardDismissible()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() }
                    }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save(enabled: enabled) } }
                        .disabled(!isValid || isSaving)
                }
            }
            .savingOverlay(isPresented: isSaving)
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .confirmationDialog("Remove Association", isPresented: $showingRemoveConfirm, titleVisibility: .visible) {
                Button("Remove Association", role: .destructive) {
                    Task { await save(enabled: nil) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .task { await loadCertificates() }
        }
    }

    private func loadCertificates() async {
        isLoadingCertificates = true
        defer { isLoadingCertificates = false }
        do {
            let raw = try await CloudflareJSONClient.shared.list(OriginPullsEndpoints.hostnameCertificates(viewModel.zoneId))
            loadError = nil
            // Issuer first: status · date alone made certificates indistinguishable.
            certificates = raw.compactMap { item in
                item.text(at: "id").map { id in
                    let label = [item.text(at: "issuer"), ZoneResourceSpecs.certificateSubtitle(item)]
                        .compactMap { $0 }.joined(separator: " · ")
                    return ResourceChoice(value: id, title: label.isEmpty ? id : label, isVerbatim: true)
                }
            }
            if certificateId.isEmpty { certificateId = certificates.first?.value ?? "" }
        } catch {
            // A failed load is not "no certificates": say so instead of
            // silently falling back to typing a raw certificate ID.
            loadError = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    private func save(enabled: Bool?) async {
        isSaving = true
        defer { isSaving = false }
        errorMessage = await viewModel.setAssociation(hostname: hostname, certificateId: certificateId, enabled: enabled)
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Saved")
            dismiss()
        }
    }
}
