import Foundation

/// Protocol defining Cloudflare IP Access Rules domain service
protocol IPAccessRulesServiceProtocol: Sendable {
    func getIPAccessRules(zoneId: String, page: Int, perPage: Int) async throws -> ([IPAccessRule], ResultInfo?)
    func createIPAccessRule(zoneId: String, mode: String, target: String, value: String, notes: String?) async throws -> IPAccessRule
    func deleteIPAccessRule(zoneId: String, ruleId: String) async throws
    func updateIPAccessRule(zoneId: String, rule: IPAccessRule, mode: String, notes: String) async throws -> IPAccessRule
}

extension IPAccessRulesServiceProtocol {
    func getIPAccessRules(zoneId: String, page: Int = 1, perPage: Int = 50) async throws -> ([IPAccessRule], ResultInfo?) {
        try await getIPAccessRules(zoneId: zoneId, page: page, perPage: perPage)
    }
}

/// Concrete domain service for Cloudflare IP Access Rules
final class IPAccessRulesService: IPAccessRulesServiceProtocol {
    static let shared = IPAccessRulesService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getIPAccessRules(zoneId: String, page: Int = 1, perPage: Int = 50) async throws -> ([IPAccessRule], ResultInfo?) {
        let queryItems = [
            URLQueryItem(name: "page", value: "\(page)"),
            URLQueryItem(name: "per_page", value: "\(perPage)")
        ]
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/firewall/access_rules/rules", queryItems: queryItems)
        let (rules, info): ([IPAccessRule]?, ResultInfo?) = try await client.performRequest(request)
        return (rules ?? [], info)
    }

    func createIPAccessRule(zoneId: String, mode: String, target: String, value: String, notes: String?) async throws -> IPAccessRule {
        let config: [String: String] = [
            "target": target,
            "value": value
        ]
        var payload: [String: Any] = [
            "mode": mode,
            "configuration": config
        ]
        if let n = notes, !n.isEmpty {
            payload["notes"] = n
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/firewall/access_rules/rules", method: "POST", body: data)
        let (rule, _): (IPAccessRule?, ResultInfo?) = try await client.performRequest(request)
        guard let r = rule else { throw APIError.cloudflareError("Failed to create IP rule") }
        return r
    }

    /// `PATCH zones/{zone_id}/firewall/access_rules/rules/{rule_id}` ("Update an IP Access rule").
    /// The body repeats the rule's existing `configuration` and changes `mode` / `notes`; the target is not edited here.
    func updateIPAccessRule(zoneId: String, rule: IPAccessRule, mode: String, notes: String) async throws -> IPAccessRule {
        let data = try JSONSerialization.data(withJSONObject: IPAccessRuleEdit.payload(rule: rule, mode: mode, notes: notes))
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/firewall/access_rules/rules/\(rule.id)", method: "PATCH", body: data)
        let (updated, _): (IPAccessRule?, ResultInfo?) = try await client.performRequest(request)
        guard let updated else { throw APIError.cloudflareError("Failed to update IP rule") }
        return updated
    }

    func deleteIPAccessRule(zoneId: String, ruleId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/firewall/access_rules/rules/\(ruleId)", method: "DELETE")
        struct DeleteRes: Codable { let id: String? }
        let (_, _): (DeleteRes?, ResultInfo?) = try await client.performRequest(request)
    }
}
