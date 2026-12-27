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
            and renews its certificate automatically. The first 100 hostnames are included; \
            each additional one costs $0.10. Wildcard hostnames are Enterprise only.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/cloudflare-for-platforms/cloudflare-for-saas/start/getting-started/"),
            emptyTitle: "No Custom Hostnames",
            emptyDescription: "Add a customer's domain to serve it from this zone.",
            fields: [
                ResourceField(path: "hostname", title: "Hostname", kind: .text(technical: true),
                              prompt: "customer.example.com", isRequired: true, isEditableAfterCreate: false),
                ResourceField(path: "custom_origin_server", title: "Custom Origin Server", kind: .text(technical: true),
                              prompt: "origin.example.com",
                              footnote: "A hostname in this zone's DNS. Leave empty to use the fallback origin.",
                              clearedValue: .null),
                ResourceField(path: "custom_origin_sni", title: "Custom Origin SNI", kind: .text(technical: true),
                              footnote: "SNI sent to the custom origin. Use :request_host_header: to pass the requested hostname.",
                              clearedValue: .null),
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
                ]), defaultValue: .text(""), clearedValue: .string("")),
                ResourceField(path: "ssl.wildcard", title: "Wildcard Certificate", kind: .toggle,
                              footnote: "Enterprise only.")
            ],
            rowTitle: { $0.text(at: "hostname") ?? "—" },
            rowSubtitle: { item in
                // Hostname and SSL status are usually both "active"; saying it
                // twice reads as two different states.
                var seen = Set<String>()
                let parts = [item.text(at: "status"), item.text(at: "ssl.status")]
                    .compactMap { $0 }
                    .filter { seen.insert($0.lowercased()).inserted }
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
        let fields: [(String, String)] = [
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
        ]
        var rows = AccountResourceSpecs.detailRows(for: item, fields: fields)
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
                ResourceField(path: "name", title: "Name", kind: .text(technical: false),
                              prompt: String(localized: "HTTP requests to S3"), clearedValue: .null),
                ResourceField(path: "dataset", title: "Dataset",
                              // One dataset list for both Logpush pages (http_requests first).
                              kind: .choice(AccountResourceSpecs.verbatimChoices(AccountResourceSpecs.logpushDatasets)),
                              isRequired: true,
                              footnote: "What to export. Some datasets need the matching product (Zero Trust, Magic, Email Security).",
                              defaultValue: .text("http_requests")),
                ResourceField(path: "destination_conf", title: "Destination", kind: .text(technical: true),
                              prompt: "s3://my-bucket/logs?region=us-east-1", isRequired: true,
                              footnote: "Where logs are delivered, as a destination URI (R2, S3, GCS, Azure, Splunk and more)."),
                // Default on, like the account-level jobs: a new job the user just
                // created must not silently start disabled.
                ResourceField(path: "enabled", title: "Enable", kind: .toggle, defaultValue: .bool(true)),
                ResourceField(path: "output_options", title: "Output Options", kind: .json,
                              footnote: LocalizedStringKey("Optional JSON, for example {\"output_type\": \"ndjson\", "
                                  + "\"timestamp_format\": \"rfc3339\"}. Leave empty for the defaults."),
                              clearedValue: .null)
            ],
            rowTitle: { $0.text(at: "name") ?? $0.text(at: "dataset") ?? "—" },
            rowSubtitle: { item in
                // Same shape as the account-level jobs. The destination URI is long,
                // truncates the row and is already in the editor; an unnamed job's
                // title already is its dataset.
                let dataset = item.text(at: "name") == nil ? nil : item.text(at: "dataset")
                let state = item["enabled"]?.boolValue.map {
                    $0 ? String(localized: "Enabled") : String(localized: "Disabled")
                }
                return AccountResourceSpecs.subtitle([dataset, state, item.text(at: "error_message")])
            },
            detailRows: { item in
                AccountResourceSpecs.detailRows(for: item, fields: [
                    ("Dataset", "dataset"), ("Destination", "destination_conf"), ("Enabled", "enabled"),
                    ("Error", "error_message"), ("Last Complete", "last_complete"), ("Last Error", "last_error"),
                    ("ID", "id")
                ])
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

// MARK: - Custom Hostnames page

/// Custom hostnames of one zone, with the fallback origin and quota above the list.
struct CustomHostnamesView: View {
    let zoneId: String

    /// Owned here, not by the header section, so the list's "+" and error
    /// suppression follow the same not-enabled state the header shows.
    @StateObject private var headerViewModel: CustomHostnamesHeaderViewModel

    init(zoneId: String) {
        self.zoneId = zoneId
        _headerViewModel = StateObject(wrappedValue: CustomHostnamesHeaderViewModel(zoneId: zoneId))
    }

    var body: some View {
        ResourceListView(
            spec: ZoneResourceSpecs.customHostnames(zoneId: zoneId),
            // Suppress the list's not-enabled error only when the header
            // already explains it. If the header loaded fine and the list
            // alone answers 1404, that error is the only signal on the page
            // and must stay visible instead of leaving a blank list.
            suppressInlineError: { [headerViewModel] message in
                headerViewModel.isNotEnabled
                    && (!CloudflareErrorPresenter.codes(in: message)
                        .filter { CloudflareErrorPresenter.notEnabledCodes.contains($0) }.isEmpty
                        || message.localizedCaseInsensitiveContains("No quota has been allocated"))
            },
            // Adding cannot work until SaaS is enabled (or while that is
            // still being checked); keep "+" visible but disabled, with the
            // reason the header card spells out.
            isCreateEnabled: headerViewModel.hasFetchedData && !headerViewModel.isNotEnabled,
            createDisabledReason: headerViewModel.isNotEnabled
                ? "Enable Cloudflare for SaaS in the dashboard before adding a custom hostname."
                : "Loading…"
        ) {
            CustomHostnamesHeaderSection(viewModel: headerViewModel)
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
        // Decide by error code, never by substring: "403" inside another
        // code (14030), a hostname or a quota figure is not a 403. The
        // not-enabled codes are 1404/1456; a bare HTTP 403 (no Cloudflare
        // code in the body) is how an unenabled zone answers some calls.
        let codes = CloudflareErrorPresenter.codes(in: message)
        if codes.contains(where: { CloudflareErrorPresenter.notEnabledCodes.contains($0) })
            || message.contains("(HTTP 403)")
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
    @ObservedObject var viewModel: CustomHostnamesHeaderViewModel
    @State private var showsEditor = false

    var body: some View {
        // One state at a time: not-enabled and load-error replace the fallback
        // rows instead of stacking a notice, an "Unknown" value, a greyed-out
        // button and an error card that all say the same thing.
        Section {
            if viewModel.isNotEnabled {
                ResourceNoticeRow(
                    text: "Cloudflare for SaaS is not enabled for this domain yet. Enable it in the dashboard (a payment method is required), then come back."
                )
                retryRow
            } else if let loadError = viewModel.loadError, viewModel.fallbackOrigin == nil {
                PlanAwareErrorSection.Row(message: loadError)
                retryRow
            } else {
                LabeledValueRow(
                    title: "Fallback Origin", value: fallbackText, isTechnical: true,
                    // Before the first load lands the origin is unknown, not "Not Set".
                    emptyText: viewModel.hasFetchedData ? "Not Set" : "Loading…"
                )
                FeatureButtonRow(
                    title: viewModel.fallbackOrigin == nil ? "Set Fallback Origin" : "Edit Fallback Origin",
                    icon: AppSymbol.edit, trailing: { RowChevron() }
                ) {
                    showsEditor = true
                }
                .disabled(viewModel.isLoading)
                if let used = viewModel.quotaUsed {
                    LabeledValueRow(
                        title: "Hostnames Used",
                        value: viewModel.quotaAllocated.map { "\(used) / \($0)" } ?? used,
                        isTechnical: true
                    )
                }
                if let hardCap = viewModel.quotaHardCap, hardCap != viewModel.quotaAllocated {
                    LabeledValueRow(title: "Hard Cap", value: hardCap, isTechnical: true)
                }
                if let loadError = viewModel.loadError {
                    PlanAwareErrorSection.Row(message: loadError)
                }
            }
        } header: {
            Text("Cloudflare for SaaS")
        } footer: {
            if !viewModel.isNotEnabled {
                FeatureFooter(
                    text: "Custom hostnames without their own origin are served from the fallback origin. Pending hostnames count towards the quota."
                )
            }
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
        .sheet(isPresented: $showsEditor) {
            FallbackOriginSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
    }

    private var retryRow: some View {
        // Pull-to-refresh reloads the hostname list only, not this header,
        // so a failed header needs its own way back.
        FeatureButtonRow(title: "Retry", icon: AppSymbol.refresh, trailing: { EmptyView() }) {
            Task { await viewModel.load() }
        }
        .disabled(viewModel.isLoading)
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: origin) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var errorMessage: String?
    @State private var showingRemoveConfirm = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: CustomHostnamesHeaderViewModel) {
        self.viewModel = viewModel
        _origin = State(initialValue: viewModel.fallbackOrigin ?? "")
    }

    private var isValid: Bool {
        let host = origin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // A bare hostname only: no scheme, path, port or userinfo, and every
        // label a valid DNS label. "https://x.com" used to pass and fail server-side.
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        let isHostname = labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63
                && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
        return isHostname && host != (viewModel.fallbackOrigin ?? "").lowercased()
    }

    /// Why Save is disabled; `nil` once the draft can be saved.
    private var saveDisabledReason: LocalizedStringKey? {
        let host = origin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.isEmpty {
            return "Enter a hostname to enable Save."
        }
        if host == (viewModel.fallbackOrigin ?? "").lowercased() {
            return "This is already the fallback origin."
        }
        return isValid ? nil : "Enter a valid hostname, without a scheme or path."
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Fallback Origin", text: $origin,
                                         prompt: "fallback.example.com", isTechnical: true)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                        FeatureFooter(text: "A proxied hostname in this zone that custom hostnames point to by default.")
                        // Why Save is greyed out, in place instead of leaving
                        // a dead button with no explanation.
                        if let saveDisabledReason {
                            FeatureFooter(text: saveDisabledReason)
                        }
                    }
                }
                if viewModel.fallbackOrigin != nil {
                    UnifiedCardGroup {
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
            .keyboardDismissible()
            .onChange(of: origin) { _ in errorMessage = nil }
            .interactiveDismissDisabled(viewModel.isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .navigationTitle("Fallback Origin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() }
                    }.disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save { await viewModel.setFallbackOrigin(origin) } } }
                            .disabled(!isValid)
                            .accessibilityHint(saveDisabledReason.map { Text($0) } ?? Text(verbatim: ""))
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
