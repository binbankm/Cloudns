import Foundation

/// Thin JSON access to the Cloudflare API for the `ResourceSpec` lists: every call goes through the
/// shared authenticated request factory (email + Global API Key) and the shared HTTP client, which
/// unwraps the `result` envelope and turns `success: false` into an error with Cloudflare's message.
protocol CloudflareJSONClientProtocol: Sendable {
    @discardableResult
    func send(_ path: String, method: String, query: [URLQueryItem], body: JSONValue?) async throws -> JSONValue?
    func listAllPages(_ path: String, query: [URLQueryItem], perPage: Int) async throws -> [JSONValue]
}

extension CloudflareJSONClientProtocol {
    func get(_ path: String, query: [URLQueryItem] = []) async throws -> JSONValue? {
        try await send(path, method: "GET", query: query, body: nil)
    }

    /// A list endpoint answered in one response (no pagination).
    func list(_ path: String, query: [URLQueryItem] = []) async throws -> [JSONValue] {
        try await get(path, query: query)?.arrayValue ?? []
    }

    func listAllPages(_ path: String, perPage: Int) async throws -> [JSONValue] {
        try await listAllPages(path, query: [], perPage: perPage)
    }

    @discardableResult
    func send(_ path: String, method: String, body: JSONValue? = nil) async throws -> JSONValue? {
        try await send(path, method: method, query: [], body: body)
    }
}

final class CloudflareJSONClient: CloudflareJSONClientProtocol {
    static let shared = CloudflareJSONClient()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func listAllPages(_ path: String, query: [URLQueryItem], perPage: Int) async throws -> [JSONValue] {
        try await PaginatedFetch.allPages(path: path, queryItems: query, perPage: perPage)
    }

    @discardableResult
    func send(_ path: String, method: String, query: [URLQueryItem], body: JSONValue?) async throws -> JSONValue? {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0.foundationObject) }
        let request = try factory.createAuthenticatedRequest(
            path: path, queryItems: query.isEmpty ? nil : query, method: method, body: data
        )
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        return raw
    }
}
