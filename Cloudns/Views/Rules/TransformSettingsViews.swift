import Combine
import SwiftUI

// MARK: - URL normalization & Managed Transforms

//
// Checked against developers.cloudflare.com on 2026-12-26. Both endpoints list
// "API Email + API Key" (Global API Key) as a supported authentication method.
// - URL normalization: `GET/PUT zones/{zone_id}/url_normalization`, body `{type, scope}`
//   (rules/normalization/settings). The docs give no plan table, so nothing is gated locally.
// - Managed Transforms: `GET/PATCH zones/{zone_id}/managed_headers`
//   (rules/transform/managed-transforms). GET returns only the items available on the zone's
//   plan, so the page renders exactly what came back and never invents the rest. Managed
//   transforms run before header transform rules and do not count towards their quota.

enum TransformSettingsEndpoints {
    static func urlNormalization(_ zoneId: String) -> String { "zones/\(zoneId)/url_normalization" }
    static func managedHeaders(_ zoneId: String) -> String { "zones/\(zoneId)/managed_headers" }
}

// MARK: URL normalization model

struct URLNormalizationSetting: Equatable, Sendable {
    var type: String
    var scope: String

    var incomingOn: Bool { scope != "none" }
    var originOn: Bool { scope == "both" }

    /// There is no "origin only": turning incoming off turns both off (official settings page).
    static func scope(incoming: Bool, origin: Bool) -> String {
        if !incoming { return "none" }
        return origin ? "both" : "incoming"
    }

    /// `nil` for values this build does not know, so the page shows Unknown instead of guessing.
    init?(json: JSONValue?) {
        guard let type = json?.text(at: "type"), ["cloudflare", "rfc3986"].contains(type),
              let scope = json?.text(at: "scope"), ["incoming", "both", "none"].contains(scope) else { return nil }
        self.type = type
        self.scope = scope
    }

    init(type: String, scope: String) {
        self.type = type
        self.scope = scope
    }

    var body: JSONValue {
        .object(["type": .string(type), "scope": .string(scope)])
    }
}

@MainActor
final class URLNormalizationViewModel: BaseLoadableViewModel {
    let zoneId: String
    /// `nil` = could not be read (shown as Unknown, never written over).
    @Published var setting: URLNormalizationSetting?
    @Published var isSaving = false
    private let client: CloudflareJSONClientProtocol

    init(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) {
        self.zoneId = zoneId
        self.client = client
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            // A failed read must surface as an error, not as "Unknown" forever.
            let raw = try await self.client.get(TransformSettingsEndpoints.urlNormalization(self.zoneId))
            self.setting = URLNormalizationSetting(json: raw)
        }
    }

    func update(_ newValue: URLNormalizationSetting) async {
        guard let previous = setting, newValue != previous, !isSaving else { return }
        setting = newValue
        isSaving = true
        defer { isSaving = false }
        do {
            let raw = try await client.send(
                TransformSettingsEndpoints.urlNormalization(zoneId), method: "PUT", body: newValue.body
            )
            if let confirmed = URLNormalizationSetting(json: raw) { setting = confirmed }
        } catch {
            setting = previous
            reportActionError(error)
        }
    }
}

struct URLNormalizationView: View {
    @StateObject private var viewModel: URLNormalizationViewModel

    init(zoneId: String) {
        _viewModel = StateObject(wrappedValue: URLNormalizationViewModel(zoneId: zoneId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            FeatureHintSection(
                summary: "Rewrite request URLs into a standard form so rules and caching see the same URL.",
                detail: "Cloudflare type also merges repeated slashes. Sending normalized URLs to the origin needs incoming normalization.",
                learnMoreURL: URL(string: "https://developers.cloudflare.com/rules/normalization/settings/")
            )
            if let errorMessage = viewModel.setting == nil ? viewModel.errorMessage : nil, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }
            UnifiedCardSection {
                UnifiedCardGroup {
                    if let setting = viewModel.setting {
                        FeaturePickerRow(
                            title: "Normalization Type", icon: AppSymbol.transform, settingId: nil,
                            zoneId: viewModel.zoneId, selection: setting.type,
                            options: [
                                FeatureOption(value: "rfc3986", title: "RFC 3986"),
                                FeatureOption(value: "cloudflare", title: "Cloudflare")
                            ],
                            isReady: !viewModel.isSaving
                        ) { type in
                            viewModel.runWrite(successToast: "URL Normalization Updated") {
                                await viewModel.update(URLNormalizationSetting(type: type, scope: setting.scope))
                            }
                        }
                        UnifiedCardDivider()
                        toggle("Normalize Incoming URLs", isOn: setting.incomingOn) { incoming in
                            let scope = URLNormalizationSetting.scope(incoming: incoming, origin: setting.originOn)
                            await viewModel.update(URLNormalizationSetting(type: setting.type, scope: scope))
                        }
                        UnifiedCardDivider()
                        toggle("Normalize URLs to Origin", isOn: setting.originOn, isReady: setting.incomingOn) { origin in
                            let scope = URLNormalizationSetting.scope(incoming: setting.incomingOn, origin: origin)
                            await viewModel.update(URLNormalizationSetting(type: setting.type, scope: scope))
                        }
                    } else {
                        IconListRow(
                            title: Text("URL Normalization"),
                            systemImage: AppIcon.urlNormalization.symbol,
                            isActive: false
                        ) {
                            Text(viewModel.hasFetchedData ? LocalizedStringKey("Unknown") : LocalizedStringKey("Loading…"))
                                .displayValue()
                        }
                        .unifiedCardRow()
                    }
                }
            } footer: {
                FeatureFooter(text: "Cloudflare's baseline normalization always applies, even when both switches are off.")
            }
        }
        .navigationTitle("URL Normalization")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    private func toggle(
        _ title: LocalizedStringKey, isOn: Bool, isReady: Bool = true,
        write: @escaping (Bool) async -> Void
    ) -> some View {
        FeatureToggleRow(
            title: title, icon: AppSymbol.link, settingId: nil, zoneId: viewModel.zoneId,
            isOn: isOn, isReady: isReady && !viewModel.isSaving,
            viewModel: viewModel, onToast: "URL Normalization Updated",
            offToast: "URL Normalization Updated", write: write
        )
    }
}

// MARK: Managed Transforms model

struct ManagedHeaderItem: Identifiable, Equatable, Sendable {
    let id: String
    var enabled: Bool
    let hasConflict: Bool
    let conflictsWith: [String]
    let isRequest: Bool

    /// An item in conflict can only be turned off, never on, until the other one is disabled.
    var canEnable: Bool { enabled || !hasConflict }

    init?(json: JSONValue, isRequest: Bool) {
        guard let id = json.text(at: "id") else { return nil }
        self.id = id
        enabled = json["enabled"]?.boolValue ?? false
        hasConflict = json["has_conflict"]?.boolValue ?? false
        conflictsWith = json["conflicts_with"]?.arrayValue?.compactMap(\.stringValue) ?? []
        self.isRequest = isRequest
    }

    init(id: String, enabled: Bool, hasConflict: Bool = false, conflictsWith: [String] = [], isRequest: Bool) {
        self.id = id
        self.enabled = enabled
        self.hasConflict = hasConflict
        self.conflictsWith = conflictsWith
        self.isRequest = isRequest
    }

    /// PATCH body holding only this item, in its own request/response bucket.
    static func patchBody(id: String, enabled: Bool, isRequest: Bool) -> JSONValue {
        let bucket = isRequest ? "managed_request_headers" : "managed_response_headers"
        return .object([bucket: .array([.object(["id": .string(id), "enabled": .bool(enabled)])])])
    }
}

/// Titles, explanations and icons for the nine documented managed transforms. Unknown ids
/// (added by Cloudflare later) fall back to the raw id so they stay visible and switchable.
enum ManagedHeaderCatalog {
    static func title(for id: String) -> LocalizedStringKey? {
        titleKey(for: id).map { LocalizedStringKey($0) }
    }

    static func titleKey(for id: String) -> String? {
        switch id {
        case "add_bot_protection_headers": return "Add bot protection headers"
        case "add_client_certificate_headers": return "Add client certificate headers"
        case "add_visitor_location_headers": return "Add visitor location headers"
        case "add_true_client_ip_headers": return "Add True-Client-IP header"
        case "remove_visitor_ip_headers": return "Remove visitor IP headers"
        case "add_waf_credential_check_status_header": return "Add leaked credentials check header"
        case "add_waf_content_scan_status_header": return "Add malicious uploads detection header"
        case "remove_x-powered-by_header": return "Remove X-Powered-By header"
        case "add_security_headers": return "Add security headers"
        default: return nil
        }
    }

    static func subtitle(for id: String) -> LocalizedStringKey? {
        switch id {
        case "add_bot_protection_headers":
            return "Add cf-bot-score, cf-verified-bot and JA3/JA4 fingerprints for your origin."
        case "add_client_certificate_headers":
            return "Add cf-cert-* headers describing the client's mTLS certificate."
        case "add_visitor_location_headers":
            return "Add cf-ipcity, cf-ipcountry and other visitor location headers."
        case "add_true_client_ip_headers":
            return "Add the true-client-ip header with the visitor's IP address."
        case "remove_visitor_ip_headers":
            return "Remove cf-connecting-ip, x-forwarded-for and true-client-ip from origin requests."
        case "add_waf_credential_check_status_header":
            return "Add the Exposed-Credential-Check header when WAF finds leaked credentials."
        case "add_waf_content_scan_status_header":
            return "Add the Malicious-Uploads-Detection header for scanned uploads."
        case "remove_x-powered-by_header":
            return "Remove the X-Powered-By header from origin responses."
        case "add_security_headers":
            return "Add x-content-type-options, x-frame-options and other security headers."
        default: return nil
        }
    }

    static func icon(for id: String) -> String {
        switch id {
        case "add_client_certificate_headers": return AppSymbol.certificate
        case "add_visitor_location_headers": return AppSymbol.location
        case "add_true_client_ip_headers", "remove_visitor_ip_headers": return AppSymbol.target
        case "remove_x-powered-by_header": return AppSymbol.conceal
        default: return AppSymbol.headers
        }
    }
}

@MainActor
final class ManagedTransformsViewModel: BaseLoadableViewModel {
    let zoneId: String
    @Published var requestItems: [ManagedHeaderItem] = []
    @Published var responseItems: [ManagedHeaderItem] = []
    @Published var savingId: String?
    private let client: CloudflareJSONClientProtocol

    init(zoneId: String, client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared) {
        self.zoneId = zoneId
        self.client = client
        super.init()
    }

    var isEmpty: Bool { requestItems.isEmpty && responseItems.isEmpty }

    func load() async {
        await executeLoadingTask {
            let raw = try await self.client.get(TransformSettingsEndpoints.managedHeaders(self.zoneId))
            self.apply(raw)
        }
    }

    /// Replaces local state with a GET/PATCH result. Only returned items are kept.
    func apply(_ raw: JSONValue?) {
        requestItems = raw?["managed_request_headers"]?.arrayValue?
            .compactMap { ManagedHeaderItem(json: $0, isRequest: true) } ?? []
        responseItems = raw?["managed_response_headers"]?.arrayValue?
            .compactMap { ManagedHeaderItem(json: $0, isRequest: false) } ?? []
    }

    func setEnabled(_ item: ManagedHeaderItem, enabled: Bool) async {
        guard savingId == nil, enabled == false || item.canEnable else { return }
        let previousRequest = requestItems
        let previousResponse = responseItems
        updateLocal(id: item.id, enabled: enabled)
        savingId = item.id
        defer { savingId = nil }
        do {
            let body = ManagedHeaderItem.patchBody(id: item.id, enabled: enabled, isRequest: item.isRequest)
            let raw = try await client.send(
                TransformSettingsEndpoints.managedHeaders(zoneId), method: "PATCH", body: body
            )
            // The PATCH response is the full updated list; trust it over the optimistic state.
            if raw != nil { apply(raw) }
        } catch {
            requestItems = previousRequest
            responseItems = previousResponse
            reportActionError(error)
        }
    }

    private func updateLocal(id: String, enabled: Bool) {
        for index in requestItems.indices where requestItems[index].id == id {
            requestItems[index].enabled = enabled
        }
        for index in responseItems.indices where responseItems[index].id == id {
            responseItems[index].enabled = enabled
        }
    }

    /// Localized title of a conflicting item, for the row caption.
    func conflictNames(for item: ManagedHeaderItem) -> [String] {
        item.conflictsWith.map { id in
            if let key = ManagedHeaderCatalog.titleKey(for: id) {
                return Bundle.main.localizedString(forKey: key, value: key, table: nil)
            }
            return id
        }
    }
}

struct ManagedTransformsView: View {
    @StateObject private var viewModel: ManagedTransformsViewModel

    init(zoneId: String) {
        _viewModel = StateObject(wrappedValue: ManagedTransformsViewModel(zoneId: zoneId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            FeatureHintSection(
                summary: "Add or remove common HTTP headers with one switch, without writing Transform Rules.",
                detail: "Cloudflare only lists the transforms available to this domain. They don't count toward the Transform Rules quota.",
                learnMoreURL: URL(string: "https://developers.cloudflare.com/rules/transform/managed-transforms/")
            )
            if !viewModel.requestItems.isEmpty {
                UnifiedCardSection(title: "Request Headers") {
                    UnifiedCardRows(items: viewModel.requestItems) { row($0) }
                }
            }
            if !viewModel.responseItems.isEmpty {
                UnifiedCardSection(title: "Response Headers") {
                    UnifiedCardRows(items: viewModel.responseItems) { row($0) }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Managed Transforms…",
            error: viewModel.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.isEmpty && viewModel.errorMessage == nil,
            empty: EmptyStateConfig(
                title: "No Managed Transforms Available",
                systemImage: AppIcon.managedTransforms.symbol,
                description: "Cloudflare returned no managed transforms for this domain's plan."
            ),
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle("Managed Transforms")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    @ViewBuilder
    private func row(_ item: ManagedHeaderItem) -> some View {
        let blocked = !item.canEnable
        FeatureToggleRow(
            title: ManagedHeaderCatalog.title(for: item.id) ?? LocalizedStringKey(item.id),
            icon: ManagedHeaderCatalog.icon(for: item.id),
            settingId: nil,
            isOn: item.enabled,
            isReady: !blocked && viewModel.savingId == nil,
            subtitle: blocked
                ? Text(conflictText(for: item))
                : ManagedHeaderCatalog.subtitle(for: item.id).map { Text($0) }
        ) { enabled in
            viewModel.runWrite(
                successToast: enabled ? "Managed Transform Enabled" : "Managed Transform Disabled"
            ) {
                await viewModel.setEnabled(item, enabled: enabled)
            }
        }
    }

    private func conflictText(for item: ManagedHeaderItem) -> LocalizedStringKey {
        let names = viewModel.conflictNames(for: item).joined(separator: ", ")
        return names.isEmpty ? "Unavailable while a conflicting transform is enabled." : "Conflicts with \(names)"
    }
}
