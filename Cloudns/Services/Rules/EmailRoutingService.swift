import Foundation

/// Protocol defining Cloudflare Email Routing domain service
protocol EmailRoutingServiceProtocol: Sendable {
    func getEmailRoutingSettings(zoneId: String) async throws -> EmailRoutingSettings?
    func enableEmailRouting(zoneId: String) async throws -> EmailRoutingSettings?
    func disableEmailRouting(zoneId: String) async throws -> EmailRoutingSettings?
    func getEmailRoutingRules(zoneId: String) async throws -> [EmailRoutingRule]
    func getEmailDestinations(accountId: String) async throws -> [EmailDestinationAddress]
    func createDestinationAddress(accountId: String, email: String) async throws -> EmailDestinationAddress
    func deleteDestinationAddress(accountId: String, addressId: String) async throws
    func getCatchAllRule(zoneId: String) async throws -> EmailRoutingRule?
    func updateCatchAllRule(zoneId: String, enabled: Bool, action: String, forwardTo: String?) async throws -> EmailRoutingRule?
    func createEmailRoutingRule(zoneId: String, rule: EmailRoutingRuleInput) async throws -> EmailRoutingRule
    func deleteEmailRoutingRule(zoneId: String, ruleId: String) async throws
    func updateEmailRoutingRule(zoneId: String, ruleId: String, body: Data) async throws -> EmailRoutingRule?
}

/// Concrete domain service for Cloudflare Email Routing
final class EmailRoutingService: EmailRoutingServiceProtocol {
    static let shared = EmailRoutingService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getEmailRoutingSettings(zoneId: String) async throws -> EmailRoutingSettings? {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing")
        let (settings, _): (EmailRoutingSettings?, ResultInfo?) = try await client.performRequest(request)
        return settings
    }

    func enableEmailRouting(zoneId: String) async throws -> EmailRoutingSettings? {
        // `POST /email/routing/enable` is deprecated; the official replacement is `POST /email/routing/dns`.
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/dns", method: "POST", body: Data("{}".utf8))
        try await performEmailRoutingDNSRequest(request)
        return try await getEmailRoutingSettings(zoneId: zoneId)
    }

    func disableEmailRouting(zoneId: String) async throws -> EmailRoutingSettings? {
        // `POST /email/routing/disable` is deprecated; the official replacement is `DELETE /email/routing/dns`.
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/dns", method: "DELETE", body: Data("{}".utf8))
        try await performEmailRoutingDNSRequest(request)
        return try await getEmailRoutingSettings(zoneId: zoneId)
    }

    /// The `/email/routing/dns` responses differ between enable (settings object) and disable
    /// (list of DNS records), so only the `success` flag is checked and settings are re-read afterwards.
    private func performEmailRoutingDNSRequest(_ request: URLRequest) async throws {
        struct Envelope: Decodable { let success: Bool }
        let data = try await client.performDataRequest(request)
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data), !envelope.success {
            throw APIError.fromCloudflareResponse(data: data, statusCode: 200, defaultMessage: "Email Routing request failed")
        }
    }

    func getEmailRoutingRules(zoneId: String) async throws -> [EmailRoutingRule] {
        let rules: [EmailRoutingRule] = try await PaginatedFetch.allPages(path: "zones/\(zoneId)/email/routing/rules", perPage: 50)
        return rules
    }

    func getEmailDestinations(accountId: String) async throws -> [EmailDestinationAddress] {
        let destinations: [EmailDestinationAddress] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/email/routing/addresses", perPage: 50)
        return destinations
    }

    func createDestinationAddress(accountId: String, email: String) async throws -> EmailDestinationAddress {
        let payload = ["email": email]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/email/routing/addresses", method: "POST", body: data)
        let (created, _): (EmailDestinationAddress?, ResultInfo?) = try await client.performRequest(request)
        guard let dest = created else { throw APIError.cloudflareError("Failed to add destination address.") }
        return dest
    }

    func deleteDestinationAddress(accountId: String, addressId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/email/routing/addresses/\(addressId)", method: "DELETE")
        struct DeleteResult: Codable { let id: String? }
        let (_, _): (DeleteResult?, ResultInfo?) = try await client.performRequest(request)
    }

    func getCatchAllRule(zoneId: String) async throws -> EmailRoutingRule? {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/rules/catch_all")
        let (rule, _): (EmailRoutingRule?, ResultInfo?) = try await client.performRequest(request)
        return rule
    }

    func updateCatchAllRule(zoneId: String, enabled: Bool, action: String, forwardTo: String?) async throws -> EmailRoutingRule? {
        var actions: [[String: Any]] = []
        if action == "forward", let forwardTo = forwardTo, !forwardTo.isEmpty {
            actions = [["type": "forward", "value": [forwardTo]]]
        } else {
            actions = [["type": "drop"]]
        }

        let payload: [String: Any] = [
            "name": "Catch-all rule",
            "enabled": enabled,
            "matchers": [["type": "all"]],
            "actions": actions
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/rules/catch_all", method: "PUT", body: data)
        let (rule, _): (EmailRoutingRule?, ResultInfo?) = try await client.performRequest(request)
        return rule
    }

    func createEmailRoutingRule(zoneId: String, rule: EmailRoutingRuleInput) async throws -> EmailRoutingRule {
        let encoder = JSONEncoder()
        let data = try encoder.encode(rule)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/rules", method: "POST", body: data)
        let (created, _): (EmailRoutingRule?, ResultInfo?) = try await client.performRequest(request)
        guard let r = created else { throw APIError.cloudflareError("Failed to create email routing rule.") }
        return r
    }

    func updateEmailRoutingRule(zoneId: String, ruleId: String, body: Data) async throws -> EmailRoutingRule? {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/rules/\(ruleId)", method: "PUT", body: body)
        let (rule, _): (EmailRoutingRule?, ResultInfo?) = try await client.performRequest(request)
        return rule
    }

    func deleteEmailRoutingRule(zoneId: String, ruleId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/email/routing/rules/\(ruleId)", method: "DELETE")
        struct DeleteResult: Codable { let id: String? }
        let (_, _): (DeleteResult?, ResultInfo?) = try await client.performRequest(request)
    }
}
