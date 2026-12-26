import Foundation

protocol AccessServiceProtocol: Sendable {
    func listAccessApps(accountId: String) async throws -> [AccessApp]
    func createAccessApp(accountId: String, name: String, domain: String, type: String, sessionDuration: String) async throws -> AccessApp
    func deleteAccessApp(accountId: String, appId: String) async throws
    func listAccessPolicies(accountId: String, appId: String) async throws -> [AccessPolicy]
    func getAccessAppRaw(accountId: String, appId: String) async throws -> JSONValue
    func updateAccessApp(accountId: String, appId: String, body: JSONValue) async throws
    func getAccessPolicyRaw(accountId: String, appId: String, policyId: String) async throws -> JSONValue
    func createAccessPolicy(accountId: String, appId: String, body: JSONValue) async throws
    func updateAccessPolicy(accountId: String, appId: String, policyId: String, body: JSONValue) async throws
    func deleteAccessPolicy(accountId: String, appId: String, policyId: String) async throws
    func updateReusableAccessPolicy(accountId: String, policyId: String, body: JSONValue) async throws
}

final class AccessService: AccessServiceProtocol {
    static let shared = AccessService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getAccessApps(accountId: String) async throws -> [AccessApp] {
        try await listAccessApps(accountId: accountId)
    }

    func listAccessApps(accountId: String) async throws -> [AccessApp] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps")
        let (apps, _): ([AccessApp]?, ResultInfo?) = try await client.performRequest(request)
        return apps ?? []
    }

    func createAccessApp(accountId: String, name: String, domain: String, type: String = "self_hosted", sessionDuration: String = "24h") async throws -> AccessApp {
        let payload: [String: Any] = [
            "name": name,
            "domain": domain,
            "type": type,
            "session_duration": sessionDuration
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps", method: "POST", body: data)
        let (app, _): (AccessApp?, ResultInfo?) = try await client.performRequest(request)
        guard let a = app else { throw APIError.cloudflareError("Failed to create Access application") }
        return a
    }

    func deleteAccessApp(accountId: String, appId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps/\(appId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func listAccessPolicies(accountId: String, appId: String) async throws -> [AccessPolicy] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps/\(appId)/policies")
        let (policies, _): ([AccessPolicy]?, ResultInfo?) = try await client.performRequest(request)
        return policies ?? []
    }

    // MARK: - Editing (Phase 3b)

    func getAccessAppRaw(accountId: String, appId: String) async throws -> JSONValue {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps/\(appId)")
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        guard let raw else { throw APIError.cloudflareError("Failed to load Access application") }
        return raw
    }

    func updateAccessApp(accountId: String, appId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/access/apps/\(appId)", method: "PUT", body: body)
    }

    func getAccessPolicyRaw(accountId: String, appId: String, policyId: String) async throws -> JSONValue {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps/\(appId)/policies/\(policyId)")
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        guard let raw else { throw APIError.cloudflareError("Failed to load Access policy") }
        return raw
    }

    func createAccessPolicy(accountId: String, appId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/access/apps/\(appId)/policies", method: "POST", body: body)
    }

    func updateAccessPolicy(accountId: String, appId: String, policyId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/access/apps/\(appId)/policies/\(policyId)", method: "PUT", body: body)
    }

    func deleteAccessPolicy(accountId: String, appId: String, policyId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/access/apps/\(appId)/policies/\(policyId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    /// Reusable policies are edited on the account-level endpoint
    /// (documented `PUT /accounts/{account_id}/access/policies/{policy_id}`); changes apply to every app using them.
    func updateReusableAccessPolicy(accountId: String, policyId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/access/policies/\(policyId)", method: "PUT", body: body)
    }

    private func send(path: String, method: String, body: JSONValue) async throws {
        let data = try JSONSerialization.data(withJSONObject: body.foundationObject)
        let request = try factory.createAuthenticatedRequest(path: path, method: method, body: data)
        let (_, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
    }
}
