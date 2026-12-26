import Foundation

protocol HyperdriveServiceProtocol: Sendable {
    func listHyperdriveConfigs(accountId: String) async throws -> [HyperdriveConfig]
    func createHyperdriveConfig(accountId: String, payload: HyperdriveCreate) async throws -> HyperdriveConfig
    func deleteHyperdriveConfig(accountId: String, configId: String) async throws
    func updateHyperdriveConfig(accountId: String, configId: String, body: JSONValue) async throws -> HyperdriveConfig
}

final class HyperdriveService: HyperdriveServiceProtocol {
    static let shared = HyperdriveService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getHyperdriveConfigs(accountId: String) async throws -> [HyperdriveConfig] {
        try await listHyperdriveConfigs(accountId: accountId)
    }

    func listHyperdriveConfigs(accountId: String) async throws -> [HyperdriveConfig] {
        let configs: [HyperdriveConfig] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/hyperdrive/configs", perPage: 100)
        return configs
    }

    func createHyperdriveConfig(accountId: String, payload: HyperdriveCreate) async throws -> HyperdriveConfig {
        let data = try JSONEncoder().encode(payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/hyperdrive/configs", method: "POST", body: data)
        let (config, _): (HyperdriveConfig?, ResultInfo?) = try await client.performRequest(request)
        guard let c = config else { throw APIError.cloudflareError("Failed to create Hyperdrive configuration") }
        return c
    }

    func deleteHyperdriveConfig(accountId: String, configId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/hyperdrive/configs/\(configId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    /// PATCH accounts/{account_id}/hyperdrive/configs/{hyperdrive_id} — partial update.
    func updateHyperdriveConfig(accountId: String, configId: String, body: JSONValue) async throws -> HyperdriveConfig {
        let data = try JSONSerialization.data(withJSONObject: body.foundationObject)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/hyperdrive/configs/\(configId)", method: "PATCH", body: data)
        let (config, _): (HyperdriveConfig?, ResultInfo?) = try await client.performRequest(request)
        guard let config else { throw APIError.cloudflareError("Failed to update Hyperdrive configuration") }
        return config
    }
}
