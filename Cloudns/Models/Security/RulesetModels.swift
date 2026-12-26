import Foundation

struct Ruleset: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String?
    let kind: String?
    let phase: String
    let rules: [WAFRule]?
}

struct WAFRule: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let action: String
    let expression: String
    let description: String?
    let enabled: Bool
    let ratelimit: RateLimitConfig?
    let action_parameters: ActionParameters?
    /// The rule exactly as Cloudflare returned it. Typed fields above only cover what the app
    /// edits; `raw` keeps everything else (e.g. `cache_key`, `logging`, `counting_expression`)
    /// so a toggle or edit never silently drops settings made in the dashboard.
    let raw: JSONValue?

    enum CodingKeys: String, CodingKey {
        case id, action, expression, description, enabled, ratelimit, action_parameters
        case raw = "_raw"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.action = try container.decodeIfPresent(String.self, forKey: .action) ?? "block"
        self.expression = try container.decodeIfPresent(String.self, forKey: .expression) ?? ""
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.ratelimit = try? container.decodeIfPresent(RateLimitConfig.self, forKey: .ratelimit)
        self.action_parameters = try? container.decodeIfPresent(ActionParameters.self, forKey: .action_parameters)
        // Cached copies carry the original under `_raw`; fresh API responses are the original.
        if let cachedRaw = try container.decodeIfPresent(JSONValue.self, forKey: .raw) {
            self.raw = cachedRaw
        } else {
            self.raw = try? JSONValue(from: decoder)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(action, forKey: .action)
        try container.encode(expression, forKey: .expression)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encode(enabled, forKey: .enabled)
        try container.encodeIfPresent(ratelimit, forKey: .ratelimit)
        try container.encodeIfPresent(action_parameters, forKey: .action_parameters)
        try container.encodeIfPresent(raw, forKey: .raw)
    }

    init(
        id: String,
        action: String = "block",
        expression: String = "(http.request.uri.path contains \"/wp-admin\")",
        description: String? = "Block Admin Endpoint Access",
        enabled: Bool = true,
        ratelimit: RateLimitConfig? = nil,
        action_parameters: ActionParameters? = nil,
        raw: JSONValue? = nil
    ) {
        self.id = id
        self.action = action
        self.expression = expression
        self.description = description
        self.enabled = enabled
        self.ratelimit = ratelimit
        self.action_parameters = action_parameters
        self.raw = raw
    }

    /// Copy with a different `enabled` flag (keeps `raw` in sync for optimistic UI updates).
    func with(enabled newValue: Bool) -> WAFRule {
        var updatedRaw = raw
        if case .object(var object) = raw {
            object["enabled"] = .bool(newValue)
            updatedRaw = .object(object)
        }
        return WAFRule(id: id, action: action, expression: expression, description: description,
                       enabled: newValue, ratelimit: ratelimit, action_parameters: action_parameters, raw: updatedRaw)
    }

    /// Trimmed description, or `nil` when it is missing or blank.
    var displayName: String? {
        guard let trimmed = description?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

struct RateLimitConfig: Codable, Equatable, Sendable {
    let characteristics: [String]?
    let mitigation_timeout: Int?
    let period: Int
    let requests_per_period: Int
}
