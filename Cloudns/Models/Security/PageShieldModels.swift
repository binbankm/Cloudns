import Foundation

// MARK: - Client-side security / Page Shield (Phase 3b)

// GET/PUT zones/{zone_id}/page_shield; GET zones/{zone_id}/page_shield/{scripts|connections|cookies}[/{id}];
// GET zones/{zone_id}/page_shield/policies (content security rules).
// developers.cloudflare.com/api/resources/page_shield/ (checked 2026-12-24); authorization lists API Token
// and "API Email + API Key". Plan table: developers.cloudflare.com/client-side-security/ — script monitoring
// on all plans; connection and cookie monitoring Business+; content security rules 0 on every plan,
// 5 with the Advanced add-on.

struct PageShieldSettings: Equatable, Sendable {
    var enabled: Bool
    var useCloudflareReportingEndpoint: Bool
    var useConnectionURLPath: Bool
    let updatedAt: String?

    init(json: JSONValue) {
        enabled = json["enabled"]?.boolValue ?? false
        useCloudflareReportingEndpoint = json["use_cloudflare_reporting_endpoint"]?.boolValue ?? true
        useConnectionURLPath = json["use_connection_url_path"]?.boolValue ?? false
        updatedAt = json["updated_at"]?.stringValue
    }

    /// PUT body: the full settings object.
    var body: JSONValue {
        .object([
            "enabled": .bool(enabled),
            "use_cloudflare_reporting_endpoint": .bool(useCloudflareReportingEndpoint),
            "use_connection_url_path": .bool(useConnectionURLPath)
        ])
    }
}

enum PageShieldResourceKind: String, CaseIterable, Identifiable, Sendable {
    case scripts
    case connections
    case cookies

    var id: String { rawValue }

    var feature: CloudflareFeature {
        switch self {
        case .scripts: return .pageShieldScripts
        case .connections: return .pageShieldConnections
        case .cookies: return .pageShieldCookies
        }
    }
}

struct PageShieldDetailRow: Identifiable, Equatable, Sendable {
    let key: String
    let value: String
    var id: String { key }
}

/// A detected script, connection or cookie. Fields differ per kind; only shared ones are typed.
struct PageShieldResource: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let host: String?
    let firstSeenAt: String?
    let lastSeenAt: String?
    let pageURLs: [String]
    let isFlaggedMalicious: Bool
    let detail: [PageShieldDetailRow]

    init?(json: JSONValue, kind: PageShieldResourceKind) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        switch kind {
        case .cookies:
            title = json["name"]?.stringValue ?? id
        case .scripts, .connections:
            title = json["url"]?.stringValue ?? id
        }
        host = json["host"]?.stringValue
        firstSeenAt = json["first_seen_at"]?.stringValue
        lastSeenAt = json["last_seen_at"]?.stringValue
        var urls = (json["page_urls"]?.arrayValue ?? []).compactMap(\.stringValue)
        if urls.isEmpty, let first = json["first_page_url"]?.stringValue { urls = [first] }
        pageURLs = urls
        isFlaggedMalicious = (json["domain_reported_malicious"]?.boolValue ?? false)
            || (json["url_reported_malicious"]?.boolValue ?? false)
        detail = Self.detailRows(json: json, kind: kind)
    }

    private static func detailRows(json: JSONValue, kind: PageShieldResourceKind) -> [PageShieldDetailRow] {
        let keys: [String]
        switch kind {
        case .scripts:
            keys = ["js_integrity_score", "malware_score", "magecart_score", "cryptomining_score", "hash", "fetched_at"]
        case .connections:
            keys = ["malicious_domain_categories", "malicious_url_categories", "url_contains_cdn_cgi_path"]
        case .cookies:
            keys = ["type", "domain_attribute", "path_attribute", "same_site_attribute",
                    "secure_attribute", "http_only_attribute", "max_age_attribute", "expires_attribute"]
        }
        return keys.compactMap { key in
            guard let value = json[key], value != .null else { return nil }
            let text = value.displayText
            return text.isEmpty ? nil : PageShieldDetailRow(key: key, value: text)
        }
    }
}

/// Content security rule (0 rules on every plan without the Client-Side Security Advanced add-on).
struct PageShieldPolicy: Identifiable, Equatable, Sendable {
    let id: String
    let description: String
    let action: String
    let enabled: Bool
    let expression: String
    let value: String

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        description = json["description"]?.stringValue ?? ""
        action = json["action"]?.stringValue ?? ""
        enabled = json["enabled"]?.boolValue ?? false
        expression = json["expression"]?.stringValue ?? ""
        value = json["value"]?.stringValue ?? ""
    }
}

/// Editable form of a content security rule.
struct PageShieldPolicyDraft: Equatable, Sendable {
    static let actions = ["allow", "log", "add_reporting_directives"]

    var description: String = ""
    var action: String = "log"
    var enabled: Bool = true
    var expression: String = ""
    var value: String = ""

    init() {}

    init(policy: PageShieldPolicy) {
        description = policy.description
        action = Self.actions.contains(policy.action) ? policy.action : "log"
        enabled = policy.enabled
        expression = policy.expression
        value = policy.value
    }

    var validationError: String? {
        if expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "Enter an expression.")
        }
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "Enter the policy value.")
        }
        return nil
    }

    var body: JSONValue {
        .object([
            "action": .string(action),
            "description": .string(description.trimmingCharacters(in: .whitespacesAndNewlines)),
            "enabled": .bool(enabled),
            "expression": .string(expression.trimmingCharacters(in: .whitespacesAndNewlines)),
            "value": .string(value.trimmingCharacters(in: .whitespacesAndNewlines))
        ])
    }
}
