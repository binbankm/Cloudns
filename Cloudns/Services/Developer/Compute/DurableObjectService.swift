import Foundation

protocol DurableObjectServiceProtocol: Sendable {
    func listDONamespaces(accountId: String) async throws -> [DurableObjectNamespace]
    func listDOObjects(accountId: String, namespaceId: String, cursor: String?, limit: Int) async throws -> (items: [DurableObjectInstance], cursor: String?)
}

final class DurableObjectService: DurableObjectServiceProtocol {
    static let shared = DurableObjectService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func listDONamespaces(accountId: String) async throws -> [DurableObjectNamespace] {
        try await PaginatedFetch.allPages(
            path: "accounts/\(accountId)/workers/durable_objects/namespaces", perPage: 100)
    }

    func listDOObjects(accountId: String, namespaceId: String, cursor: String? = nil, limit: Int = 100) async throws -> (items: [DurableObjectInstance], cursor: String?) {
        var queryItems = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let c = cursor, !c.isEmpty { queryItems.append(URLQueryItem(name: "cursor", value: c)) }
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/durable_objects/namespaces/\(namespaceId)/objects", queryItems: queryItems)
        let (objs, info): ([DurableObjectInstance]?, ResultInfo?) = try await client.performRequest(request)
        guard let objs else { throw APIError.invalidResponse }
        return (objs, info?.cursor ?? info?.cursors?.after)
    }
}
