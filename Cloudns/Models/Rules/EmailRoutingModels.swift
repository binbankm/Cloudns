import Foundation

struct EmailRoutingSettings: Codable, Equatable, Sendable {
    let id: String?
    let tag: String?
    let name: String?
    let enabled: Bool?
    let status: String?

    var isEnabled: Bool { enabled ?? false }
}

struct EmailRoutingMatcher: Codable, Equatable, Sendable {
    let type: String
    let field: String?
    let value: String?
}

struct EmailRoutingAction: Codable, Equatable, Sendable {
    let type: String
    let value: [String]?
}

struct EmailRoutingRule: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let tag: String?
    let name: String?
    let enabled: Bool?
    let priority: Int?
    let matchers: [EmailRoutingMatcher]
    let actions: [EmailRoutingAction]
    /// Who manages the rule: `api` (dashboard, API, Terraform) or `wrangler` (a Worker's wrangler config).
    let source: String?
    /// Public tag of the Worker that owns a `wrangler` rule. Required on write when `source` is `wrangler`.
    let ownerWorkerTag: String?

    enum CodingKeys: String, CodingKey {
        case id, tag, name, enabled, priority, matchers, actions, source
        case ownerWorkerTag = "owner_worker_tag"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.tag = try container.decodeIfPresent(String.self, forKey: .tag)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled)
        self.priority = try container.decodeIfPresent(Int.self, forKey: .priority)
        self.matchers = try container.decodeIfPresent([EmailRoutingMatcher].self, forKey: .matchers) ?? []
        self.actions = try container.decodeIfPresent([EmailRoutingAction].self, forKey: .actions) ?? []
        self.source = try? container.decodeIfPresent(String.self, forKey: .source)
        self.ownerWorkerTag = try? container.decodeIfPresent(String.self, forKey: .ownerWorkerTag)
    }

    init(
        id: String,
        tag: String? = nil,
        name: String? = nil,
        enabled: Bool? = true,
        priority: Int? = 0,
        matchers: [EmailRoutingMatcher] = [],
        actions: [EmailRoutingAction] = [],
        source: String? = nil,
        ownerWorkerTag: String? = nil
    ) {
        self.id = id
        self.tag = tag
        self.name = name
        self.enabled = enabled
        self.priority = priority
        self.matchers = matchers
        self.actions = actions
        self.source = source
        self.ownerWorkerTag = ownerWorkerTag
    }

    var isEnabled: Bool { enabled ?? false }

    /// The rule is managed by a Worker's wrangler configuration.
    var isWranglerManaged: Bool { source == "wrangler" }

    /// A wrangler rule can only be written back with its owner Worker tag; without it the app keeps it read-only.
    var isEditable: Bool {
        guard isWranglerManaged else { return true }
        return !(ownerWorkerTag ?? "").isEmpty
    }

    var matchAddress: String? {
        matchers.first(where: { $0.type == "literal" })?.value
    }

    var actionSummary: String {
        guard let action = actions.first else { return String(localized: "No action") }
        switch action.type {
        case "forward": return action.value?.joined(separator: ", ") ?? String(localized: "Forward")
        case "worker": return action.value?.first.map { "Worker · \($0)" } ?? "Worker"
        case "drop": return String(localized: "Drop")
        default: return action.type
        }
    }

    var forwardTo: String? {
        actions.first(where: { $0.type == "forward" })?.value?.joined(separator: ", ")
    }

    var isCatchAll: Bool { matchers.contains { $0.type == "all" } }
}

struct EmailRoutingRuleInput: Codable, Sendable {
    let name: String?
    let enabled: Bool
    let matchers: [EmailRoutingMatcher]
    let actions: [EmailRoutingAction]

    static func forward(name: String?, to matchAddress: String, destination: String, enabled: Bool) -> EmailRoutingRuleInput {
        .init(
            name: name,
            enabled: enabled,
            matchers: [.init(type: "literal", field: "to", value: matchAddress)],
            actions: [.init(type: "forward", value: [destination])]
        )
    }
}

struct EmailDestinationAddress: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let tag: String?
    let email: String
    let verified: String?
    let created: String?

    var isVerified: Bool { verified != nil }
}

// MARK: - EmailRoutingRuleEdit

/// Body for "Update routing rule" (`PUT zones/{zone_id}/email/routing/rules/{rule_identifier}`).
///
/// Per the API reference: exactly one matcher (`literal` needs `field: "to"`), `actions` is required and a
/// forward action takes exactly one verified destination; `priority` defaults to 0 when omitted, so the
/// rule's current priority is sent back to keep its order.
enum EmailRoutingRuleEdit {
    static func payload(rule: EmailRoutingRule, matchAddress: String, destination: String?, enabled: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "enabled": enabled,
            "matchers": [["type": "literal", "field": "to", "value": matchAddress]]
        ]
        if let destination, rule.actions.first?.type == "forward" || rule.actions.isEmpty {
            body["actions"] = [["type": "forward", "value": [destination]]]
        } else {
            body["actions"] = rule.actions.map { action -> [String: Any] in
                var item: [String: Any] = ["type": action.type]
                if let value = action.value { item["value"] = value }
                return item
            }
        }
        if let name = rule.name, !name.isEmpty {
            body["name"] = name
        }
        if let priority = rule.priority {
            body["priority"] = priority
        }
        // Update routing rule: `owner_worker_tag` is required when `source` is `wrangler`; omitting
        // `source` would default the rule to `api` and take it away from the Worker.
        if rule.isWranglerManaged, let owner = rule.ownerWorkerTag, !owner.isEmpty {
            body["source"] = "wrangler"
            body["owner_worker_tag"] = owner
        }
        return body
    }

    /// Joins a local part with the zone name unless a full address was typed.
    static func fullAddress(_ input: String, zoneName: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.contains("@") || zoneName.isEmpty { return trimmed }
        return "\(trimmed)@\(zoneName)"
    }
}
