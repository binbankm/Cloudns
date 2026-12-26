import Foundation

protocol AlertingServiceProtocol: Sendable {
    func listAvailableAlertTypes(accountId: String) async throws -> [AlertingAvailableType]
    func listAlertingWebhooks(accountId: String) async throws -> [AlertingWebhookDestination]
    /// `POST …/alerting/v3/destinations/webhooks` (Create a webhook destination).
    func createAlertingWebhook(accountId: String, body: Data) async throws
    /// `PUT …/alerting/v3/destinations/webhooks/{webhook_id}` (rename only).
    func updateAlertingWebhook(accountId: String, webhookId: String, body: Data) async throws
    func deleteAlertingWebhook(accountId: String, webhookId: String) async throws
    func listAlertingPolicies(accountId: String) async throws -> [AlertingPolicy]
    func deleteAlertingPolicy(accountId: String, policyId: String) async throws
    /// `POST /accounts/{account_id}/alerting/v3/policies` (Create a Notification policy).
    func createAlertingPolicy(accountId: String, body: Data) async throws
    /// `PUT /accounts/{account_id}/alerting/v3/policies/{policy_id}` (Update a Notification policy).
    func updateAlertingPolicy(accountId: String, policyId: String, body: Data) async throws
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

    func createAlertingWebhook(accountId: String, body: Data) async throws {
        let path = "accounts/\(accountId)/alerting/v3/destinations/webhooks"
        let request = try factory.createAuthenticatedRequest(path: path, method: "POST", body: body)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func updateAlertingWebhook(accountId: String, webhookId: String, body: Data) async throws {
        let path = "accounts/\(accountId)/alerting/v3/destinations/webhooks/\(webhookId)"
        let request = try factory.createAuthenticatedRequest(path: path, method: "PUT", body: body)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteAlertingWebhook(accountId: String, webhookId: String) async throws {
        let path = "accounts/\(accountId)/alerting/v3/destinations/webhooks/\(webhookId)"
        let request = try factory.createAuthenticatedRequest(path: path, method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func listAlertingPolicies(accountId: String) async throws -> [AlertingPolicy] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies")
        let (policies, _): ([AlertingPolicy]?, ResultInfo?) = try await client.performRequest(request)
        return policies ?? []
    }

    func createAlertingPolicy(accountId: String, body: Data) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies", method: "POST", body: body)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func updateAlertingPolicy(accountId: String, policyId: String, body: Data) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies/\(policyId)", method: "PUT", body: body)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteAlertingPolicy(accountId: String, policyId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/alerting/v3/policies/\(policyId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}
