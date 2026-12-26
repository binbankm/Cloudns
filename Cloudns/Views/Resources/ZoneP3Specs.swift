import Combine
import SwiftUI

// MARK: - Zone P3 resource lists (Custom Hostnames, Logpush)

// Checked against developers.cloudflare.com on 2026-12-26 (api-research §6–§7). All endpoints
// list "API Email + API Key" (Global API Key) as a supported authentication method.

extension ZoneResourceSpecs {
    // MARK: Custom Hostnames (Cloudflare for SaaS)

    /// `GET/POST zones/{zone_id}/custom_hostnames`, `PATCH/DELETE …/custom_hostnames/{id}`.
    /// The list is paginated. Editing sends only changed fields; `hostname` cannot change.
    /// https://developers.cloudflare.com/api/resources/custom_hostnames/
    static func customHostnames(
        zoneId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "zones/\(zoneId)/custom_hostnames"
        return ResourceSpec(
            title: "Custom Hostnames",
            itemTitle: "Custom Hostname",
            icon: AppIcon.customHostnames.symbol,
            hintSummary: "Serve your customers' own domains from this zone with Cloudflare for SaaS.",
            hintDetail: """
            Each custom hostname needs a CNAME record pointing to this zone. Cloudflare issues \
            and renews its certificate automatically.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/cloudflare-for-platforms/cloudflare-for-saas/start/getting-started/"),
            notice: """
            Cloudflare for SaaS must be enabled in the dashboard first (a payment method is \
            required). Free, Pro and Business include 100 custom hostnames; each additional \
            hostname costs $0.10. Wildcard hostnames are Enterprise only. Error 1404 usually \
            means it is not enabled yet (community reports).
            """,
            emptyTitle: "No Custom Hostnames",
            emptyDescription: "Add a customer's domain to serve it from this zone.",
            fields: [
                ResourceField(path: "hostname", title: "Hostname", kind: .text(technical: true),
                              prompt: "customer.example.com", isRequired: true, isEditableAfterCreate: false),
                ResourceField(path: "custom_origin_server", title: "Custom Origin Server", kind: .text(technical: true),
                              prompt: "origin.example.com",
                              footnote: "A hostname in this zone's DNS. Leave empty to use the fallback origin."),
                ResourceField(path: "custom_origin_sni", title: "Custom Origin SNI", kind: .text(technical: true),
                              footnote: "SNI sent to the custom origin. Use :request_host_header: to pass the requested hostname."),
                ResourceField(path: "ssl.method", title: "Validation Method", kind: .choice([
                    ResourceChoice(value: "http", title: "HTTP", isVerbatim: true),
                    ResourceChoice(value: "txt", title: "TXT", isVerbatim: true),
                    ResourceChoice(value: "email", title: "Email")
                ]), footnote: "With HTTP validation, edit and save again after the CNAME points here to finish verification.",
                defaultValue: .text("http")),
                ResourceField(path: "ssl.bundle_method", title: "Bundle Method", kind: .choice([
                    ResourceChoice(value: "ubiquitous", title: "Ubiquitous"),
                    ResourceChoice(value: "optimal", title: "Optimal"),
                    ResourceChoice(value: "force", title: "Force")
                ]), defaultValue: .text("ubiquitous")),
                ResourceField(path: "ssl.certificate_authority", title: "Certificate Authority", kind: .choice([
                    ResourceChoice(value: "", title: "Default"),
                    ResourceChoice(value: "digicert", title: "DigiCert", isVerbatim: true),
                    ResourceChoice(value: "google", title: "Google", isVerbatim: true),
                    ResourceChoice(value: "lets_encrypt", title: "Let's Encrypt", isVerbatim: true),
                    ResourceChoice(value: "ssl_com", title: "SSL.com", isVerbatim: true)
                ]), defaultValue: .text("")),
                ResourceField(path: "ssl.wildcard", title: "Wildcard Certificate", kind: .toggle,
                              footnote: "Enterprise only.")
            ],
            rowTitle: { $0.text(at: "hostname") ?? "—" },
            rowSubtitle: { item in
                let parts = [item.text(at: "status"), item.text(at: "ssl.status")].compactMap { $0 }
                return parts.isEmpty ? nil : parts.joined(separator: " · ")
            },
            detailRows: customHostnameDetails,
            // `ssl.type` is always "dv"; the dotted ssl.* fields merge into this object.
            fixedBody: ["ssl": .object(["type": .string("dv")])],
            updateSendsChangesOnly: true,
            api: ResourceAPI(
                list: { try await client.listAllPages(base, perPage: 50) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in
                    try await client.send("\(base)/\(id)", method: "PATCH", body: CustomHostnamePayload.patchBody(body))
                },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }

    private static func customHostnameDetails(_ item: JSONValue) -> [(String, String)] {
        var rows: [(String, String)] = [
            ("Status", "status"), ("SSL Status", "ssl.status"), ("Validation Method", "ssl.method"),
            ("Certificate Authority", "ssl.certificate_authority"), ("Bundle Method", "ssl.bundle_method"),
            ("Wildcard Certificate", "ssl.wildcard"), ("Custom Origin Server", "custom_origin_server"),
            ("Custom Origin SNI", "custom_origin_sni"),
            ("Ownership Verification Name", "ownership_verification.name"),
            ("Ownership Verification Type", "ownership_verification.type"),
            ("Ownership Verification Value", "ownership_verification.value"),
            ("Ownership Verification URL", "ownership_verification_http.http_url"),
            ("Ownership Verification Body", "ownership_verification_http.http_body"),
            ("Created", "created_at")
        ].compactMap { title, path in item.text(at: path).map { (title, $0) } }
        if let expires = item.text(at: "ssl.expires_on") {
            rows.append(("SSL Expires", String(expires.prefix(10))))
        }
        for record in item["ssl"]?["validation_records"]?.arrayValue ?? [] {
            rows += [
                ("Validation TXT Name", "txt_name"), ("Validation TXT Value", "txt_value"),
                ("Validation HTTP URL", "http_url"), ("Validation HTTP Body", "http_body"),
                ("Validation CNAME", "cname"), ("Validation CNAME Target", "cname_target"),
                ("Validation Status", "status")
            ].compactMap { title, path in record.text(at: path).map { (title, $0) } }
            if let emails = record["emails"]?.arrayValue?.compactMap(\.stringValue), !emails.isEmpty {
                rows.append(("Validation Emails", emails.joined(separator: ", ")))
            }
        }
        if let errors = item["verification_errors"]?.arrayValue?.compactMap(\.stringValue), !errors.isEmpty {
            rows.append(("Verification Errors", errors.joined(separator: "; ")))
        }
        let sslErrors = item["ssl"]?["validation_errors"]?.arrayValue?.compactMap { $0.text(at: "message") } ?? []
        if !sslErrors.isEmpty {
            rows.append(("SSL Validation Errors", sslErrors.joined(separator: "; ")))
        }
        return rows
    }

    // MARK: Logpush jobs (zone level)

    /// `GET/POST zones/{zone_id}/logpush/jobs`, `PUT/DELETE …/jobs/{job_id}`. The list is
    /// answered in one response (no pagination). Same fields as the account-level jobs.
    /// https://developers.cloudflare.com/api/resources/logpush/
    static func zoneLogpushJobs(
        zoneId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "zones/\(zoneId)/logpush/jobs"
        return ResourceSpec(
            title: "Logpush",
            itemTitle: "Logpush Job",
            icon: AppIcon.logpush.symbol,
            hintSummary: "Push this domain's logs to your own storage as they happen.",
            hintDetail: """
            Pick a dataset and a destination such as an S3 or R2 bucket. Some destinations \
            must verify ownership before a job can use them.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/logs/logpush/"),
            notice: """
            Logpush is billed by usage: each account includes 25 GB a month to internal \
            destinations (R2, Pipelines) and 25 GB to external ones, then $0.03/GB internal \
            or $0.10/GB external. Destination storage charges are separate.
            """,
            emptyTitle: "No Logpush Jobs",
            emptyDescription: "Add a job to push this domain's logs to your storage.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false), prompt: "HTTP requests to S3"),
                ResourceField(path: "dataset", title: "Dataset",
                              kind: .choice(LogpushDatasets.all.map {
                                  ResourceChoice(value: $0, title: $0, isVerbatim: true)
                              }),
                              isRequired: true, defaultValue: .text("http_requests")),
                ResourceField(path: "destination_conf", title: "Destination", kind: .text(technical: true),
                              prompt: "s3://my-bucket/logs", isRequired: true),
                ResourceField(path: "enabled", title: "Enabled", kind: .toggle),
                ResourceField(path: "output_options", title: "Output Options (JSON)", kind: .json,
                              footnote: "Optional. For example field_names, output_type and timestamp_format.")
            ],
            rowTitle: { $0.text(at: "name") ?? $0.text(at: "dataset") ?? "—" },
            rowSubtitle: { item in
                var parts = [item.text(at: "dataset"), item.text(at: "destination_conf")].compactMap { $0 }
                if item["enabled"]?.boolValue == false { parts.append("disabled") }
                if let error = item.text(at: "error_message") { parts.append(error) }
                return parts.isEmpty ? nil : parts.joined(separator: " · ")
            },
            detailRows: { item in
                [("Dataset", "dataset"), ("Destination", "destination_conf"), ("Enabled", "enabled"),
                 ("Last Complete", "last_complete"), ("Last Error", "last_error"), ("Error", "error_message")]
                    .compactMap { title, path in item.text(at: path).map { (title, $0) } }
            },
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PUT", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Payload helpers

private enum CustomHostnamePayload {
    /// `fixedBody` always adds `ssl: {type: dv}`. On a PATCH that changed no SSL field that
    /// lone object would be sent on its own, so drop it; a real SSL change keeps the type.
    static func patchBody(_ body: JSONValue) -> JSONValue {
        guard var object = body.objectValue,
              object["ssl"] == .object(["type": .string("dv")]) else { return body }
        object.removeValue(forKey: "ssl")
        return .object(object)
    }
}

/// The 39 Logpush dataset ids from the API reference; shown verbatim.
private enum LogpushDatasets {
    static let all = [
        "access_requests", "account_abuse_protection_events", "ai_gateway_events", "audit_logs",
        "audit_logs_v2", "biso_user_actions", "casb_findings", "device_posture_results",
        "dex_application_tests", "dex_device_state_events", "dlp_forensic_copies",
        "dns_firewall_logs", "dns_logs", "email_security_alerts",
        "email_security_post_delivery_events", "firewall_events", "gateway_dns", "gateway_http",
        "gateway_network", "http_requests", "ipsec_logs", "magic_bgp_logs", "magic_ids_detections",
        "mcp_portal_logs", "mnm_flow_logs", "nel_reports", "network_analytics_logs",
        "page_shield_events", "sinkhole_http_logs", "spectrum_events", "ssh_logs",
        "turnstile_events", "warp_config_changes", "warp_toggle_changes", "websocket_analytics",
        "workers_trace_events", "zaraz_events", "zero_trust_network_sessions", "zero_trust_risk_events"
    ]
}

// MARK: - Custom Hostnames page

/// Custom hostnames of one zone, with the fallback origin and quota above the list.
struct CustomHostnamesView: View {
    let zoneId: String

    var body: some View {
        ResourceListView(spec: ZoneResourceSpecs.customHostnames(zoneId: zoneId)) {
            CustomHostnamesHeaderSection(zoneId: zoneId)
        }
    }
}

@MainActor
final class CustomHostnamesHeaderViewModel: BaseLoadableViewModel {
    let zoneId: String
    /// `nil` = not set (or not readable yet; `loadError` says which).
    @Published var fallbackOrigin: String?
    @Published var fallbackStatus: String?
    @Published var quotaAllocated: String?
    @Published var quotaUsed: String?
    @Published var quotaHardCap: String?
    /// Cloudflare for SaaS looks unenabled (error 1404 / 403, per community reports).
    @Published var isNotEnabled = false
    @Published var loadError: String?
    @Published var isSaving = false
    private let client: CloudflareJSONClientProtocol

    private var fallbackPath: String { "zones/\(zoneId)/custom_hostnames/fallback_origin" }
    private var quotaPath: String { "zones/\(zoneId)/custom_hostnames/quota" }

    init(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) {
        self.zoneId = zoneId
        self.client = client
        super.init()
    }

    /// Fallback origin and quota load independently; failures stay in the header section
    /// instead of failing the whole page.
    func load() async {
        await executeLoadingTask {
            self.isNotEnabled = false
            self.loadError = nil
            do {
                let fallback = try await self.client.get(self.fallbackPath)
                self.fallbackOrigin = fallback?.text(at: "origin")
                self.fallbackStatus = fallback?.text(at: "status")
            } catch {
                self.note(error)
            }
            do {
                let quota = try await self.client.get(self.quotaPath)
                self.quotaAllocated = quota?.text(at: "allocated")
                self.quotaUsed = quota?.text(at: "used")
                self.quotaHardCap = quota?.text(at: "hard_cap")
            } catch {
                self.note(error)
            }
        }
    }

    private func note(_ error: Error) {
        let message = APIError.formatCloudflareError(error.localizedDescription)
        if message.contains("1404") || message.contains("403")
            || message.localizedCaseInsensitiveContains("No quota has been allocated") {
            isNotEnabled = true
        } else if loadError == nil {
            loadError = message
        }
    }

    /// Sets the fallback origin. Returns an error message, or `nil` on success.
    func setFallbackOrigin(_ origin: String) async -> String? {
        await write {
            try await self.client.send(
                self.fallbackPath, method: "PUT",
                body: .object(["origin": .string(origin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())])
            )
        }
    }

    /// Removes the fallback origin. Returns an error message, or `nil` on success.
    func removeFallbackOrigin() async -> String? {
        await write { try await self.client.send(self.fallbackPath, method: "DELETE") }
    }

    private func write(_ action: () async throws -> Void) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            try await action()
            await load()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}

/// Fallback origin and quota above the custom hostname list.
struct CustomHostnamesHeaderSection: View {
    @StateObject private var viewModel: CustomHostnamesHeaderViewModel
    @State private var showsEditor = false

    init(zoneId: String) {
        _viewModel = StateObject(wrappedValue: CustomHostnamesHeaderViewModel(zoneId: zoneId))
    }

    var body: some View {
        Section {
            if viewModel.isNotEnabled {
                ResourceNoticeRow(
                    text: "Cloudflare for SaaS is not enabled for this domain yet. Enable it in the dashboard (a payment method is required), then come back."
                )
            }
            LabeledValueRow(
                title: "Fallback Origin", value: fallbackText, isTechnical: true,
                emptyText: viewModel.loadError == nil ? "Not Set" : "Unknown"
            )
            FeatureButtonRow(
                title: viewModel.fallbackOrigin == nil ? "Set Fallback Origin" : "Edit Fallback Origin",
                icon: AppSymbol.edit, trailing: { RowChevron() }
            ) {
                showsEditor = true
            }
            if let used = viewModel.quotaUsed {
                LabeledValueRow(title: "Hostnames Used", value: used, isTechnical: true)
            }
            if let allocated = viewModel.quotaAllocated {
                LabeledValueRow(title: "Quota Allocated", value: allocated, isTechnical: true)
            }
            if let hardCap = viewModel.quotaHardCap {
                LabeledValueRow(title: "Hard Cap", value: hardCap, isTechnical: true)
            }
            if let loadError = viewModel.loadError {
                HStack(spacing: 8) {
                    Image(systemName: AppSymbol.warning)
                        .foregroundStyle(StatusTone.error.textColor)
                        .accessibilityHidden(true)
                    ErrorMessageText(loadError, font: .caption, alignment: .leading)
                }
            }
        } header: {
            Text("Cloudflare for SaaS")
        } footer: {
            FeatureFooter(
                text: "Custom hostnames without their own origin are served from the fallback origin. Pending hostnames count towards the quota."
            )
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
        .sheet(isPresented: $showsEditor) {
            FallbackOriginSheet(viewModel: viewModel)
        }
    }

    private var fallbackText: String {
        guard let origin = viewModel.fallbackOrigin else { return "" }
        guard let status = viewModel.fallbackStatus else { return origin }
        return "\(origin) · \(status)"
    }
}

/// Sets or removes the fallback origin.
struct FallbackOriginSheet: View {
    @ObservedObject var viewModel: CustomHostnamesHeaderViewModel
    @State private var origin: String
    @State private var errorMessage: String?
    @State private var showingRemoveConfirm = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: CustomHostnamesHeaderViewModel) {
        self.viewModel = viewModel
        _origin = State(initialValue: viewModel.fallbackOrigin ?? "")
    }

    private var isValid: Bool {
        !origin.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Fallback Origin", text: $origin,
                                     prompt: "fallback.example.com", isTechnical: true)
                } footer: {
                    FeatureFooter(text: "A proxied hostname in this zone that custom hostnames point to by default.")
                }
                if viewModel.fallbackOrigin != nil {
                    Section {
                        FeatureDestructiveRow(
                            title: "Remove Fallback Origin", icon: AppSymbol.delete,
                            isRunning: viewModel.isSaving
                        ) {
                            showingRemoveConfirm = true
                        }
                        .disabled(viewModel.isSaving)
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .confirmationDialog("Remove Fallback Origin", isPresented: $showingRemoveConfirm, titleVisibility: .visible) {
                Button("Remove Fallback Origin", role: .destructive) {
                    Task { await save { await viewModel.removeFallbackOrigin() } }
                }
                Button("Cancel", role: .cancel) {}
            }
            .navigationTitle("Fallback Origin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save { await viewModel.setFallbackOrigin(origin) } } }
                            .disabled(!isValid)
                    }
                }
            }
        }
    }

    private func save(_ action: () async -> String?) async {
        errorMessage = await action()
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Saved")
            dismiss()
        }
    }
}
