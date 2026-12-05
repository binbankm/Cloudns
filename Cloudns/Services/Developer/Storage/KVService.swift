import Foundation

protocol KVServiceProtocol: Sendable {
    func getKVNamespaces(accountId: String) async throws -> [KVNamespace]
    func listKVNamespaces(accountId: String) async throws -> [KVNamespace]
    func createKVNamespace(accountId: String, title: String) async throws -> KVNamespace
    func deleteKVNamespace(accountId: String, namespaceId: String) async throws
    func getKVKeys(accountId: String, namespaceId: String) async throws -> [KVKey]
    func listKVKeys(accountId: String, namespaceId: String, prefix: String?, limit: Int) async throws -> [KVKey]
    func getKVValue(accountId: String, namespaceId: String, key: String) async throws -> String
    func saveKVValue(accountId: String, namespaceId: String, key: String, value: String, expirationTTL: Int?) async throws
    func deleteKVKey(accountId: String, namespaceId: String, key: String) async throws
}

final class KVService: KVServiceProtocol {
    static let shared = KVService()
    
    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared
    
    private static let safeKVCharSet: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#[]@!$&'()*+,;=")
        return set
    }()
    
    private init() {}
    
    func getKVNamespaces(accountId: String) async throws -> [KVNamespace] {
        try await listKVNamespaces(accountId: accountId)
    }
    
    func listKVNamespaces(accountId: String) async throws -> [KVNamespace] {
        // Default page size is 20; fetch every page.
        let namespaces: [KVNamespace] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/storage/kv/namespaces", perPage: 100)
        return namespaces
    }
    
    func createKVNamespace(accountId: String, title: String) async throws -> KVNamespace {
        let payload = ["title": title]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/storage/kv/namespaces", method: "POST", body: data)
        let (ns, _): (KVNamespace?, ResultInfo?) = try await client.performRequest(request)
        guard let item = ns else { throw APIError.cloudflareError("Failed to create KV namespace") }
        return item
    }
    
    func deleteKVNamespace(accountId: String, namespaceId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/storage/kv/namespaces/\(namespaceId)", method: "DELETE")
        struct DeleteRes: Codable { let id: String? }
        let (_, _): (DeleteRes?, ResultInfo?) = try await client.performRequest(request)
    }
    
    func getKVKeys(accountId: String, namespaceId: String) async throws -> [KVKey] {
        try await listKVKeys(accountId: accountId, namespaceId: namespaceId, prefix: nil, limit: 1000)
    }
    
    func listKVKeys(accountId: String, namespaceId: String, prefix: String? = nil, limit: Int = 100) async throws -> [KVKey] {
        var queryItems = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let p = prefix, !p.isEmpty {
            queryItems.append(URLQueryItem(name: "prefix", value: p))
        }
        // `limit` is the page size; follow `result_info.cursor` to list every key.
        let keys: [KVKey] = try await PaginatedFetch.allCursorPages(
            path: "accounts/\(accountId)/storage/kv/namespaces/\(namespaceId)/keys",
            queryItems: queryItems
        )
        return keys
    }
    
    func getKVValue(accountId: String, namespaceId: String, key: String) async throws -> String {
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: Self.safeKVCharSet) ?? key
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/storage/kv/namespaces/\(namespaceId)/values/\(encodedKey)")
        let data = try await client.performDataRequest(request)
        return String(data: data, encoding: .utf8) ?? ""
    }
    
    func saveKVValue(accountId: String, namespaceId: String, key: String, value: String, expirationTTL: Int? = nil) async throws {
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: Self.safeKVCharSet) ?? key
        var queryItems: [URLQueryItem]?
        if let ttl = expirationTTL { queryItems = [URLQueryItem(name: "expiration_ttl", value: "\(ttl)")] }
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/storage/kv/namespaces/\(namespaceId)/values/\(encodedKey)",
            queryItems: queryItems,
            method: "PUT",
            body: value.data(using: .utf8),
            contentType: "text/plain"
        )
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
    
    func deleteKVKey(accountId: String, namespaceId: String, key: String) async throws {
        let encodedKey = key.addingPercentEncoding(withAllowedCharacters: Self.safeKVCharSet) ?? key
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/storage/kv/namespaces/\(namespaceId)/values/\(encodedKey)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}
