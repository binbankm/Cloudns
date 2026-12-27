import Foundation

protocol GatewayServiceProtocol: Sendable {
    func listGatewayRules(accountId: String) async throws -> [GatewayRule]
    func createGatewayRule(accountId: String, name: String, action: String, traffic: String, enabled: Bool, filters: [String]) async throws -> GatewayRule
    func deleteGatewayRule(accountId: String, ruleId: String) async throws
    /// `GET accounts/{account_id}/gateway/rules/{rule_id}` as raw JSON, so a full replacement keeps every field.
    func getGatewayRuleRaw(accountId: String, ruleId: String) async throws -> [String: JSONValue]
    /// `PATCH accounts/{account_id}/gateway/rules/{rule_id}`.
    func patchGatewayRule(accountId: String, ruleId: String, body: Data) async throws
    /// `PUT accounts/{account_id}/gateway/rules/{rule_id}`.
    func replaceGatewayRule(accountId: String, ruleId: String, body: Data) async throws
}

final class GatewayService: GatewayServiceProtocol {
    static let shared = GatewayService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func listGatewayRules(accountId: String) async throws -> [GatewayRule] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules")
        let (rules, _): ([GatewayRule]?, ResultInfo?) = try await client.performRequest(request)
        guard let rules else { throw APIError.invalidResponse }
        return rules
    }

    func createGatewayRule(
        accountId: String,
        name: String,
        action: String = "block",
        traffic: String,
        enabled: Bool = true,
        filters: [String] = ["dns"]
    ) async throws -> GatewayRule {
        var payload: [String: Any] = [
            "name": name,
            "action": action,
            "traffic": traffic,
            "enabled": enabled
        ]
        if !filters.isEmpty {
            payload["filters"] = filters
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules", method: "POST", body: data)
        let (rule, _): (GatewayRule?, ResultInfo?) = try await client.performRequest(request)
        guard let r = rule else { throw APIError.cloudflareError("Failed to create Gateway rule") }
        return r
    }

    func getGatewayRuleRaw(accountId: String, ruleId: String) async throws -> [String: JSONValue] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules/\(ruleId)")
        let (rule, _): ([String: JSONValue]?, ResultInfo?) = try await client.performRequest(request)
        guard let rule else { throw APIError.cloudflareError("Gateway rule not found") }
        return rule
    }

    func patchGatewayRule(accountId: String, ruleId: String, body: Data) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules/\(ruleId)", method: "PATCH", body: body)
        try await client.performVoidRequest(request)
    }

    func replaceGatewayRule(accountId: String, ruleId: String, body: Data) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules/\(ruleId)", method: "PUT", body: body)
        try await client.performVoidRequest(request)
    }

    func deleteGatewayRule(accountId: String, ruleId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/gateway/rules/\(ruleId)", method: "DELETE")
        try await client.performVoidRequest(request)
    }
}
