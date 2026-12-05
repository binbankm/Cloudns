import Foundation

protocol AlertingServiceProtocol: Sendable {
    func listAvailableAlertTypes(accountId: String) async throws -> [AlertingAvailableType]
    func listAlertingWebhooks(accountId: String) async throws -> [AlertingWebhookDestination]
    func listAlertingPolicies(accountId: String) async throws -> [AlertingPolicy]
    func deleteAlertingPolicy(accountId: String, policyId: String) async throws
}

final class AlertingService: AlertingServiceProtocol {
    static let shared = AlertingService()
    
    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared
    
    private init() {}
    
    func listAvailableAlertTypes(accountId: String) async throws -> [AlertingAvailableType] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/available_alerts")
        // `result` is an object grouped by product, e.g. {"Origin Monitoring": [ {...}, ... ], ...}
        let (groups, _): ([String: [AlertingAvailableType]]?, ResultInfo?) = try await client.performRequest(request)
        guard let groups else { return [] }
        return groups.keys.sorted().flatMap { groups[$0] ?? [] }
    }
    
    func listAlertingWebhooks(accountId: String) async throws -> [AlertingWebhookDestination] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/destinations/webhooks")
        let (hooks, _): ([AlertingWebhookDestination]?, ResultInfo?) = try await client.performRequest(request)
        return hooks ?? []
    }
    
    func listAlertingPolicies(accountId: String) async throws -> [AlertingPolicy] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies")
        let (policies, _): ([AlertingPolicy]?, ResultInfo?) = try await client.performRequest(request)
        return policies ?? []
    }
    
    func deleteAlertingPolicy(accountId: String, policyId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies/\(policyId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}
