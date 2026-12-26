import Foundation

// MARK: - Gateway Rules Models

public struct GatewayRule: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let action: String
    public let enabled: Bool
    public let filters: [String]?
    public let traffic: String?
    public let identity: String?
    public let precedence: Int?
    public let description: String?
    public let createdAt: String?
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, action, enabled, filters, traffic, identity, precedence, description
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(id: String, name: String, action: String = "block", enabled: Bool = true, traffic: String? = "dns.security.category in {1}", precedence: Int? = 1) {
        self.id = id
        self.name = name
        self.action = action
        self.enabled = enabled
        self.filters = nil
        self.traffic = traffic
        self.identity = nil
        self.precedence = precedence
        self.description = nil
        self.createdAt = nil
        self.updatedAt = nil
    }
}

// MARK: - GatewayRuleEdit

/// Request bodies for editing a Gateway rule.
///
/// - Name / description / enabled only: `PATCH accounts/{account_id}/gateway/rules/{rule_id}`
///   ("Patch a Zero Trust Gateway rule" accepts exactly description, enabled, name, precedence).
/// - Action or traffic changed: `PUT .../gateway/rules/{rule_id}` replaces the whole rule, so the body is
///   built from the rule as currently stored (GET), keeping only writable fields.
enum GatewayRuleEdit {
    /// Writable fields of "Update a Zero Trust Gateway rule"; read-only ones (id, created_at, version, …) are dropped.
    static let writableKeys: Set<String> = [
        "action", "description", "device_posture", "enabled", "expiration", "filters",
        "identity", "name", "precedence", "rule_settings", "schedule", "traffic"
    ]

    static func needsReplace(original: GatewayRule, action: String, traffic: String) -> Bool {
        original.action != action || (original.traffic ?? "") != traffic
    }

    static func patchBody(name: String, description: String, enabled: Bool) -> [String: Any] {
        ["name": name, "description": description, "enabled": enabled]
    }

    /// Full replacement body. `rule_settings` is dropped when the action changes, because settings only
    /// apply to specific actions (API reference: "Settings apply only to specific rule types").
    static func replaceBody(
        current: [String: JSONValue],
        name: String,
        description: String,
        enabled: Bool,
        action: String,
        traffic: String
    ) -> [String: Any] {
        var body: [String: Any] = [:]
        for (key, value) in current where writableKeys.contains(key) {
            if case .null = value { continue }
            if key == "expiration", case .object(var expiration) = value {
                expiration["expired"] = nil
                body[key] = JSONValue.object(expiration).foundationObject
                continue
            }
            body[key] = value.foundationObject
        }
        var originalAction: String?
        if case .string(let value)? = current["action"] { originalAction = value }
        if originalAction != action {
            body["rule_settings"] = nil
        }
        body["name"] = name
        body["description"] = description
        body["enabled"] = enabled
        body["action"] = action
        body["traffic"] = traffic
        return body
    }
}
