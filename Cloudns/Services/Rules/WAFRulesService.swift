import Foundation

/// Protocol defining Cloudflare WAF rulesets, Transform Rules, and Cache Rules domain service
protocol WAFRulesServiceProtocol: Sendable {
    func fetchRulesetByPhase(zoneId: String, phase: String) async throws -> Ruleset?
    /// `GET zones/{zone_id}/rulesets` (List zone rulesets): names of the managed rulesets a zone can execute.
    func listZoneRulesets(zoneId: String) async throws -> [RulesetSummary]
    /// PATCH a rule with a full JSON definition built by `RulePayloadBuilder`. Returns the updated ruleset when Cloudflare sends it.
    func updateRule(zoneId: String, rulesetId: String, ruleId: String, body: Data) async throws -> Ruleset?
    /// PATCH only a `position` object to reorder a rule without changing its definition.
    func moveRule(zoneId: String, rulesetId: String, ruleId: String, position: RulePosition) async throws -> Ruleset?
    func deleteWAFRule(zoneId: String, rulesetId: String, ruleId: String) async throws
    func createWAFRule(zoneId: String, rulesetId: String, action: String, expression: String, description: String?, enabled: Bool, ratelimit: RateLimitConfig?, actionParameters: ActionParameters?) async throws -> Ruleset
    func createRuleset(zoneId: String, phase: String, action: String, expression: String, description: String?, enabled: Bool, ratelimit: RateLimitConfig?, actionParameters: ActionParameters?) async throws -> Ruleset
    /// Adds a rule given as a raw JSON object to the phase entry point, creating the entry point when missing.
    func createRawRule(zoneId: String, phase: String, rule: Data) async throws -> Ruleset
}

extension WAFRulesServiceProtocol {
    func createWAFRule(
        zoneId: String,
        rulesetId: String,
        action: String,
        expression: String,
        description: String?,
        enabled: Bool,
        ratelimit: RateLimitConfig? = nil,
        actionParameters: ActionParameters? = nil
    ) async throws -> Ruleset {
        try await createWAFRule(zoneId: zoneId, rulesetId: rulesetId, action: action, expression: expression, description: description, enabled: enabled, ratelimit: ratelimit, actionParameters: actionParameters)
    }

    func createRuleset(
        zoneId: String,
        phase: String,
        action: String,
        expression: String,
        description: String?,
        enabled: Bool,
        ratelimit: RateLimitConfig? = nil,
        actionParameters: ActionParameters? = nil
    ) async throws -> Ruleset {
        try await createRuleset(zoneId: zoneId, phase: phase, action: action, expression: expression, description: description, enabled: enabled, ratelimit: ratelimit, actionParameters: actionParameters)
    }
}

/// Concrete domain service for Cloudflare WAF rulesets, Transform Rules, and Cache Rules
final class WAFRulesService: WAFRulesServiceProtocol {
    static let shared = WAFRulesService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    /// Returns `nil` only when the phase entry point does not exist yet (HTTP 404).
    /// Any other failure is thrown so callers never mistake a failed read for an empty
    /// ruleset and then overwrite the existing rules.
    func listZoneRulesets(zoneId: String) async throws -> [RulesetSummary] {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/rulesets")
        let (rulesets, _): ([RulesetSummary]?, ResultInfo?) = try await client.performRequest(request)
        return rulesets ?? []
    }

    func fetchRulesetByPhase(zoneId: String, phase: String) async throws -> Ruleset? {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/rulesets/phases/\(phase)/entrypoint")
        let (data, httpResponse) = try await client.performRawRequest(request)
        if httpResponse.statusCode == 404 {
            return nil
        }
        if httpResponse.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
        }
        let decoded: CloudflareResponse<Ruleset>
        do {
            decoded = try JSONDecoder().decode(CloudflareResponse<Ruleset>.self, from: data)
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
        guard decoded.success else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode)
        }
        return decoded.result
    }

    func updateRule(zoneId: String, rulesetId: String, ruleId: String, body: Data) async throws -> Ruleset? {
        try await patchRule(zoneId: zoneId, rulesetId: rulesetId, ruleId: ruleId, body: body)
    }

    func moveRule(zoneId: String, rulesetId: String, ruleId: String, position: RulePosition) async throws -> Ruleset? {
        let data = try JSONSerialization.data(withJSONObject: ["position": position.jsonObject])
        return try await patchRule(zoneId: zoneId, rulesetId: rulesetId, ruleId: ruleId, body: data)
    }

    /// The update endpoint answers with the whole ruleset. A body that does not decode as a ruleset is
    /// not treated as a failure (the write already succeeded); callers then reload instead.
    private func patchRule(zoneId: String, rulesetId: String, ruleId: String, body: Data) async throws -> Ruleset? {
        let request = try factory.createAuthenticatedRequest(
            path: "zones/\(zoneId)/rulesets/\(rulesetId)/rules/\(ruleId)",
            method: "PATCH",
            body: body
        )
        let (data, httpResponse) = try await client.performRawRequest(request)
        if httpResponse.statusCode == 401 {
            throw APIError.unauthorized
        }
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
        }
        guard let decoded = try? JSONDecoder().decode(CloudflareResponse<Ruleset>.self, from: data) else {
            return nil
        }
        guard decoded.success else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode)
        }
        return decoded.result
    }

    func deleteWAFRule(zoneId: String, rulesetId: String, ruleId: String) async throws {
        let request = try factory.createAuthenticatedRequest(
            path: "zones/\(zoneId)/rulesets/\(rulesetId)/rules/\(ruleId)",
            method: "DELETE"
        )
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func createWAFRule(
        zoneId: String,
        rulesetId: String,
        action: String,
        expression: String,
        description: String?,
        enabled: Bool,
        ratelimit: RateLimitConfig?,
        actionParameters: ActionParameters?
    ) async throws -> Ruleset {
        var payload: [String: Any] = [
            "action": action,
            "expression": expression,
            "enabled": enabled
        ]
        if let desc = description { payload["description"] = desc }
        if let ap = actionParameters {
            let data = try JSONEncoder().encode(ap)
            payload["action_parameters"] = try JSONSerialization.jsonObject(with: data)
        }
        if let rl = ratelimit {
            let data = try JSONEncoder().encode(rl)
            payload["ratelimit"] = try JSONSerialization.jsonObject(with: data)
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(
            path: "zones/\(zoneId)/rulesets/\(rulesetId)/rules",
            method: "POST",
            body: data
        )
        let (ruleset, _): (Ruleset?, ResultInfo?) = try await client.performRequest(request)
        guard let rs = ruleset else { throw APIError.cloudflareError("Failed to create rule.") }
        return rs
    }

    func createRuleset(
        zoneId: String,
        phase: String,
        action: String,
        expression: String,
        description: String?,
        enabled: Bool,
        ratelimit: RateLimitConfig?,
        actionParameters: ActionParameters?
    ) async throws -> Ruleset {
        // PUT on the entry point replaces every rule in the phase. Re-check first: if the entry point
        // already exists (e.g. the screen's earlier read failed), append the rule instead of overwriting.
        // A failed read throws here, so nothing is written.
        if let existing = try await fetchRulesetByPhase(zoneId: zoneId, phase: phase) {
            return try await createWAFRule(
                zoneId: zoneId,
                rulesetId: existing.id,
                action: action,
                expression: expression,
                description: description,
                enabled: enabled,
                ratelimit: ratelimit,
                actionParameters: actionParameters
            )
        }
        var rulePayload: [String: Any] = [
            "action": action,
            "expression": expression,
            "enabled": enabled
        ]
        if let desc = description { rulePayload["description"] = desc }
        if let ap = actionParameters {
            let data = try JSONEncoder().encode(ap)
            rulePayload["action_parameters"] = try JSONSerialization.jsonObject(with: data)
        }
        if let rl = ratelimit {
            let data = try JSONEncoder().encode(rl)
            rulePayload["ratelimit"] = try JSONSerialization.jsonObject(with: data)
        }
        let payload: [String: Any] = [
            "description": "\(phase) ruleset",
            "rules": [rulePayload]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(
            path: "zones/\(zoneId)/rulesets/phases/\(phase)/entrypoint",
            method: "PUT",
            body: data
        )
        let (ruleset, _): (Ruleset?, ResultInfo?) = try await client.performRequest(request)
        guard let rs = ruleset else { throw APIError.cloudflareError("Failed to create ruleset.") }
        return rs
    }

    /// Add rule: POST zones/{zone_id}/rulesets/{ruleset_id}/rules (ruleset-engine/rulesets-api/add-rule).
    /// Missing entry point: PUT zones/{zone_id}/rulesets/phases/{phase}/entrypoint with the single rule.
    /// The entry point is re-read first so an existing phase is never overwritten.
    func createRawRule(zoneId: String, phase: String, rule: Data) async throws -> Ruleset {
        let path: String
        let method: String
        let body: Data
        if let existing = try await fetchRulesetByPhase(zoneId: zoneId, phase: phase) {
            path = "zones/\(zoneId)/rulesets/\(existing.id)/rules"
            method = "POST"
            body = rule
        } else {
            let ruleObject = try JSONSerialization.jsonObject(with: rule)
            let payload: [String: Any] = ["description": "\(phase) ruleset", "rules": [ruleObject]]
            path = "zones/\(zoneId)/rulesets/phases/\(phase)/entrypoint"
            method = "PUT"
            body = try JSONSerialization.data(withJSONObject: payload)
        }
        let request = try factory.createAuthenticatedRequest(path: path, method: method, body: body)
        let (ruleset, _): (Ruleset?, ResultInfo?) = try await client.performRequest(request)
        guard let rs = ruleset else { throw APIError.cloudflareError("Failed to create rule.") }
        return rs
    }
}
