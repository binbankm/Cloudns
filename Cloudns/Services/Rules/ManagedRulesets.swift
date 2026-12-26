import Foundation

// MARK: - RulesetSummary

/// One entry of `GET zones/{zone_id}/rulesets` (List zone rulesets). The list does not include rules.
struct RulesetSummary: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String?
    let description: String?
    let kind: String?
    let phase: String?
}

// MARK: - ManagedDeployment

/// What an `execute` rule in `http_request_firewall_managed` deploys and how it is overridden.
struct ManagedDeployment: Equatable, Sendable {
    let rulesetId: String?
    /// Ruleset-level action override, `nil` = each rule keeps its default action.
    let overrideAction: String?
    /// Ruleset-level status override, `nil` = default (only the rules Cloudflare enables by default).
    let overrideEnabled: Bool?
    let tagOverrideCount: Int
    let ruleOverrideCount: Int
}

// MARK: - ManagedRulesetOverrides

/// Reads and writes ruleset-level overrides of a deployed managed ruleset.
///
/// Sources (developers.cloudflare.com):
/// - ruleset-engine/managed-rulesets/override-managed-ruleset (updated 2026-12-18): overrides live in
///   `action_parameters.overrides` of the execute rule; ruleset level, `categories` (tags) and `rules`;
///   overridable properties are `action` and `enabled`.
/// - waf/managed-rules/reference/cloudflare-managed-ruleset: ruleset actions Block, Log,
///   Non-Interactive Challenge, Managed Challenge, Interactive Challenge; "Default" removes the override.
/// - waf/managed-rules: Free Managed Ruleset on all plans (deployed by default on Free), Cloudflare
///   Managed Ruleset from Pro.
///
/// Tag and rule overrides set in the dashboard are always kept unchanged.
enum ManagedRulesetOverrides {
    static let rulesetActions = ["block", "log", "js_challenge", "managed_challenge", "challenge"]

    static func deployment(of rule: WAFRule) -> ManagedDeployment {
        let parameters = actionParameters(of: rule)
        let overrides = parameters["overrides"] as? [String: Any] ?? [:]
        return ManagedDeployment(
            rulesetId: parameters["id"] as? String,
            overrideAction: overrides["action"] as? String,
            overrideEnabled: overrides["enabled"] as? Bool,
            tagOverrideCount: (overrides["categories"] as? [Any])?.count ?? 0,
            ruleOverrideCount: (overrides["rules"] as? [Any])?.count ?? 0
        )
    }

    /// Full rule definition for `PATCH .../rules/{rule_id}` with the new ruleset-level overrides.
    /// `nil` removes that override (back to the managed ruleset's defaults).
    static func payload(original: WAFRule, action: String?, rulesetEnabled: Bool?) throws -> [String: Any] {
        var body = try RulePayloadBuilder.payload(original: original, edit: .toggling(original, to: original.enabled))
        var parameters = body["action_parameters"] as? [String: Any] ?? [:]
        var overrides = parameters["overrides"] as? [String: Any] ?? [:]

        if let action, !action.isEmpty {
            overrides["action"] = action
        } else {
            overrides.removeValue(forKey: "action")
        }
        if let rulesetEnabled {
            overrides["enabled"] = rulesetEnabled
        } else {
            overrides.removeValue(forKey: "enabled")
        }

        if overrides.isEmpty {
            parameters.removeValue(forKey: "overrides")
        } else {
            parameters["overrides"] = overrides
        }
        body["action_parameters"] = parameters
        return body
    }

    static func body(original: WAFRule, action: String?, rulesetEnabled: Bool?) throws -> Data {
        try JSONSerialization.data(withJSONObject: payload(original: original, action: action, rulesetEnabled: rulesetEnabled))
    }

    private static func actionParameters(of rule: WAFRule) -> [String: Any] {
        guard let object = rule.raw?.foundationObject as? [String: Any] else { return [:] }
        return object["action_parameters"] as? [String: Any] ?? [:]
    }
}
