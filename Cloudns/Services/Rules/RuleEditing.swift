import Foundation

// MARK: - RulePosition

/// Where a rule goes inside its ruleset.
/// Source: ruleset-engine/rulesets-api/update-rule ("Change the order of a rule in a ruleset"):
/// `before` / `after` take a rule ID (empty string = first / last), `index` starts at 1.
enum RulePosition: Equatable, Sendable {
    case before(String)
    case after(String)
    case index(Int)

    var jsonObject: [String: Any] {
        switch self {
        case .before(let id): return ["before": id]
        case .after(let id): return ["after": id]
        case .index(let value): return ["index": value]
        }
    }
}

// MARK: - RuleOrdering

/// Pure helpers that turn a list reorder into one Cloudflare `position` request.
enum RuleOrdering {
    /// Same semantics as `Array.move(fromOffsets:toOffset:)` (SwiftUI `onMove`).
    static func applyingMove(_ ids: [String], from source: IndexSet, to destination: Int) -> [String] {
        var result = ids
        let moving = source.sorted().map { ids[$0] }
        for index in source.sorted(by: >) {
            result.remove(at: index)
        }
        let removedBefore = source.filter { $0 < destination }.count
        let insertAt = min(max(0, destination - removedBefore), result.count)
        result.insert(contentsOf: moving, at: insertAt)
        return result
    }

    /// Position that places `ruleId` where it sits in `newOrder`: before its new successor,
    /// or last (`after: ""`) when it has none. `nil` when the rule is missing or alone.
    static func position(for ruleId: String, in newOrder: [String]) -> RulePosition? {
        guard newOrder.count > 1, let index = newOrder.firstIndex(of: ruleId) else { return nil }
        if index + 1 < newOrder.count {
            return .before(newOrder[index + 1])
        }
        return .after("")
    }

    /// New order after moving one rule up (`offset < 0`) or down (`offset > 0`); `nil` when out of range.
    static func moving(_ ruleId: String, by offset: Int, in ids: [String]) -> [String]? {
        guard let index = ids.firstIndex(of: ruleId) else { return nil }
        let target = index + offset
        guard offset != 0, ids.indices.contains(target) else { return nil }
        var result = ids
        result.remove(at: index)
        result.insert(ruleId, at: target)
        return result
    }
}

// MARK: - RuleEdit

/// What a rule editor wants to write. Fields not covered here are preserved from the original rule.
struct RuleEdit: Sendable {
    var action: String
    var expression: String
    var description: String?
    var enabled: Bool
    /// Typed rate limit values. `nil` keeps the original `ratelimit` unchanged.
    var ratelimit: RateLimitConfig?
    /// Typed action parameters. Only `managedActionParameterKeys` are replaced; other keys of the
    /// original `action_parameters` are kept (unless the action itself changes).
    var actionParameters: ActionParameters?
    var managedActionParameterKeys: Set<String>

    /// Edit that only flips `enabled` and keeps everything else exactly as Cloudflare returned it.
    static func toggling(_ rule: WAFRule, to enabled: Bool) -> RuleEdit {
        RuleEdit(action: rule.action, expression: rule.expression, description: rule.description,
                 enabled: enabled, ratelimit: nil, actionParameters: nil, managedActionParameterKeys: [])
    }
}

// MARK: - RulePayloadBuilder

/// Builds the body for `PATCH zones/{zone_id}/rulesets/{ruleset_id}/rules/{rule_id}`.
///
/// The docs require the full rule definition in an update ("You must include all the rule fields that
/// you want to be part of the new rule definition, even if you are not changing their values"), so the
/// builder starts from the rule as returned by Cloudflare, keeps only writable fields, and overlays the edit.
enum RulePayloadBuilder {
    /// Writable rule fields (Rulesets API rule object). Read-only fields such as `id`, `version`,
    /// `last_updated` and `categories` are never sent back.
    static let writableKeys: Set<String> = [
        "action", "action_parameters", "description", "enabled", "exposed_credential_check",
        "expression", "logging", "ratelimit", "ref"
    ]

    /// Rate limit keys the app edits; others (`counting_expression`, `score_per_period`, ...) are kept.
    static let managedRatelimitKeys: Set<String> = ["characteristics", "mitigation_timeout", "period", "requests_per_period"]

    /// JSON body for the PATCH request.
    static func body(original: WAFRule, edit: RuleEdit) throws -> Data {
        try JSONSerialization.data(withJSONObject: payload(original: original, edit: edit))
    }

    static func payload(original: WAFRule, edit: RuleEdit) throws -> [String: Any] {
        var body = try baseObject(for: original).filter { writableKeys.contains($0.key) }

        body["action"] = edit.action
        body["expression"] = edit.expression
        body["enabled"] = edit.enabled
        if let description = edit.description?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty {
            body["description"] = description
        } else {
            body.removeValue(forKey: "description")
        }

        // action_parameters belong to an action: when the action changes, the old ones are dropped.
        let typedParameters = try edit.actionParameters.map { try jsonDictionary($0) } ?? [:]
        if edit.action != original.action {
            setOrRemove(&body, "action_parameters", typedParameters)
        } else if edit.actionParameters != nil || !edit.managedActionParameterKeys.isEmpty {
            let original = (body["action_parameters"] as? [String: Any]) ?? [:]
            var merged = original
            for key in edit.managedActionParameterKeys {
                merged.removeValue(forKey: key)
            }
            for (key, value) in typedParameters {
                merged[key] = mergedNested(key: key, original: original[key], new: value)
            }
            setOrRemove(&body, "action_parameters", merged)
        }

        if let ratelimit = edit.ratelimit {
            var merged = (body["ratelimit"] as? [String: Any]) ?? [:]
            for key in managedRatelimitKeys {
                merged.removeValue(forKey: key)
            }
            merged.merge(try jsonDictionary(ratelimit)) { _, new in new }
            body["ratelimit"] = merged
        }
        return body
    }

    /// Objects where the form edits only some members; the rest (e.g. `edge_ttl.status_code_ttl`) is kept.
    static let nestedManagedKeys: [String: Set<String>] = [
        "edge_ttl": ["mode", "default"],
        "browser_ttl": ["mode", "default"],
        "uri": ["path", "query"],
        "from_value": ["status_code", "target_url", "preserve_query_string"]
    ]

    private static func mergedNested(key: String, original: Any?, new: Any) -> Any {
        guard let managed = nestedManagedKeys[key],
              var originalObject = original as? [String: Any],
              let newObject = new as? [String: Any] else { return new }
        for member in managed {
            originalObject.removeValue(forKey: member)
        }
        originalObject.merge(newObject) { _, new in new }
        return originalObject
    }

    private static func setOrRemove(_ body: inout [String: Any], _ key: String, _ value: [String: Any]) {
        if value.isEmpty {
            body.removeValue(forKey: key)
        } else {
            body[key] = value
        }
    }

    /// The original rule as a JSON dictionary: the raw API object when available, otherwise the typed fields.
    static func baseObject(for rule: WAFRule) throws -> [String: Any] {
        if let raw = rule.raw, case .object = raw, let object = raw.foundationObject as? [String: Any] {
            return object
        }
        var object: [String: Any] = [
            "action": rule.action,
            "expression": rule.expression,
            "enabled": rule.enabled
        ]
        if let description = rule.description { object["description"] = description }
        if let parameters = rule.action_parameters { object["action_parameters"] = try jsonDictionary(parameters) }
        if let ratelimit = rule.ratelimit { object["ratelimit"] = try jsonDictionary(ratelimit) }
        return object
    }

    static func jsonDictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}

// MARK: - JSONValue → Foundation

extension JSONValue {
    /// Foundation object for `JSONSerialization`. Whole numbers become `Int` so IDs, TTLs and status
    /// codes are written as `3600`, not `3600.0`.
    var foundationObject: Any {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            if value.rounded() == value, abs(value) < 9_007_199_254_740_992 {
                return Int(value)
            }
            return value
        case .bool(let value):
            return value
        case .null:
            return NSNull()
        case .array(let values):
            return values.map(\.foundationObject)
        case .object(let dict):
            return dict.mapValues(\.foundationObject)
        }
    }
}

// MARK: - Rate limiting

enum RateLimitRules {
    static let challengeActions: Set<String> = ["managed_challenge", "js_challenge", "challenge"]
    static let allActions = ["block", "managed_challenge", "js_challenge", "log"]

    /// Actions offered for a plan.
    ///
    /// Free: only `block`. Tested against the live API on a Free zone (2026-12-25): `managed_challenge`,
    /// `js_challenge`, `challenge` and `log` all return "not entitled to use the <action> action in ratelimiting".
    /// Pro and above keep every action; they were not tested on a live account, so Cloudflare decides.
    static func allowedActions(tier: PlanTier) -> [String] {
        tier == .free ? ["block"] : allActions
    }

    /// Whether a rule sends a mitigation duration instead of `mitigation_timeout: 0` (request throttling).
    ///
    /// Free: always a duration. Throttling (`mitigation_timeout: 0`) returns "not entitled to use throttle
    /// behaviour" on a Free zone (live API, 2026-12-25), so Free only accepts block for 10 seconds.
    /// Pro/Business: challenge actions throttle (waf/rate-limiting-rules/parameters); not tested live.
    /// Enterprise: always a duration.
    static func usesDuration(action: String, tier: PlanTier) -> Bool {
        switch tier {
        case .free, .enterprise:
            return true
        default:
            return !challengeActions.contains(action)
        }
    }

    /// Cloudflare rejects a duration shorter than the period with code 20156
    /// ("mitigation_timeout must be zero, equal to the period or greater than the period").
    static func isValid(timeout: Int, period: Int) -> Bool {
        timeout == 0 || timeout >= period
    }

    /// Durations from `options` that are valid for `period`.
    static func validTimeouts(_ options: [Int], period: Int) -> [Int] {
        options.filter { isValid(timeout: $0, period: period) }
    }

    /// Keeps `timeout` when valid; otherwise the shortest valid option, or the period itself.
    static func normalizedTimeout(_ timeout: Int, period: Int, options: [Int]) -> Int {
        if isValid(timeout: timeout, period: period) { return timeout }
        return validTimeouts(options, period: period).filter { $0 > 0 }.min() ?? period
    }
}

// MARK: - Phases

/// Zone entry point phases used by the rule screens (Rulesets API phase names).
enum RulesetPhase {
    static let wafCustom = "http_request_firewall_custom"
    static let wafManaged = "http_request_firewall_managed"
    static let rateLimit = "http_ratelimit"
    static let cacheSettings = "http_request_cache_settings"
    static let urlRewrite = "http_request_transform"
    static let requestHeaders = "http_request_late_transform"
    static let responseHeaders = "http_response_headers_transform"
    static let singleRedirect = "http_request_dynamic_redirect"
    static let origin = "http_request_origin"
    static let configSettings = "http_config_settings"
    static let responseCompression = "http_response_compression"
    static let customErrors = "http_custom_errors"
}
