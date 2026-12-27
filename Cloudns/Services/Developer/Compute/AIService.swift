import Foundation

protocol AIServiceProtocol: Sendable {
    func listAIGateways(accountId: String) async throws -> [AIGateway]
    func createAIGateway(accountId: String, id: String) async throws
    func deleteAIGateway(accountId: String, id: String) async throws
    func getAIGatewayRaw(accountId: String, id: String) async throws -> JSONValue
    func updateAIGateway(accountId: String, id: String, body: JSONValue) async throws -> AIGateway?
    func getWorkersAIModels(accountId: String) async throws -> [AIModel]
    func listAIModels(accountId: String, search: String?) async throws -> [AIModel]
    func runAIChat(accountId: String, model: String, messages: [[String: String]]) async throws -> String
}

final class AIService: AIServiceProtocol {
    static let shared = AIService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func listAIGateways(accountId: String) async throws -> [AIGateway] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai-gateway/gateways")
        let (gateways, _): ([AIGateway]?, ResultInfo?) = try await client.performRequest(request)
        guard let gateways else { throw APIError.invalidResponse }
        return gateways
    }

    func createAIGateway(accountId: String, id: String) async throws {
        // cache_ttl, cache_invalidate_on_update, rate_limiting_interval and rate_limiting_limit
        // are required by the API; 0 / false means caching and rate limiting are off.
        let payload: [String: Any] = [
            "id": id,
            "collect_logs": true,
            "cache_ttl": 0,
            "cache_invalidate_on_update": false,
            "rate_limiting_interval": 0,
            "rate_limiting_limit": 0,
            // Docs: "New gateways must have authentication enabled."
            "authentication": true
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai-gateway/gateways", method: "POST", body: data)
        try await client.performVoidRequest(request)
    }

    func deleteAIGateway(accountId: String, id: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai-gateway/gateways/\(id)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func getWorkersAIModels(accountId: String) async throws -> [AIModel] {
        try await listAIModels(accountId: accountId)
    }

    func listAIModels(accountId: String, search: String? = nil) async throws -> [AIModel] {
        var queryItems: [URLQueryItem] = []
        if let s = search, !s.isEmpty {
            queryItems.append(URLQueryItem(name: "search", value: s))
        }
        let models: [AIModel] = try await PaginatedFetch.allPages(
            path: "accounts/\(accountId)/ai/models/search", queryItems: queryItems, perPage: 50)
        return models
    }

    func runAIChat(accountId: String, model: String, messages: [[String: String]]) async throws -> String {
        let payload: [String: Any] = ["messages": messages]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai/run/\(model)", method: "POST", body: data)
        struct AIRunResult: Codable {
            let response: String?
            let result: String?
            let output: String?
        }
        let (res, _): (AIRunResult?, ResultInfo?) = try await client.performRequest(request)
        guard let reply = res?.response ?? res?.result ?? res?.output, !reply.isEmpty else {
            throw APIError.invalidResponse
        }
        return reply
    }

    func getAIGatewayRaw(accountId: String, id: String) async throws -> JSONValue {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai-gateway/gateways/\(id)")
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        guard let raw else { throw APIError.cloudflareError("Failed to load AI Gateway") }
        return raw
    }

    /// Saves the gateway and returns what Cloudflare stored (the PUT response), so screens show the saved values.
    @discardableResult
    func updateAIGateway(accountId: String, id: String, body: JSONValue) async throws -> AIGateway? {
        let data = try JSONSerialization.data(withJSONObject: body.foundationObject)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/ai-gateway/gateways/\(id)", method: "PUT", body: data)
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        return raw.flatMap(AIGateway.init(raw:))
    }
}
