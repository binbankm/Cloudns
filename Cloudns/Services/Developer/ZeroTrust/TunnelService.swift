import Foundation

protocol TunnelServiceProtocol: Sendable {
    func getTunnels(accountId: String) async throws -> [CFTunnel]
    func createTunnel(accountId: String, name: String) async throws -> CFTunnel
    func deleteTunnel(accountId: String, tunnelId: String) async throws
    func getTunnelConfigurations(accountId: String, tunnelId: String) async throws -> [TunnelIngressRule]
    func updateTunnelConfigurations(accountId: String, tunnelId: String, ingressRules: [TunnelIngressRule]) async throws
    func getTunnelToken(accountId: String, tunnelId: String) async throws -> String?
    func getTunnelConnectors(accountId: String, tunnelId: String) async throws -> [TunnelConnector]
}

final class TunnelService: TunnelServiceProtocol {
    static let shared = TunnelService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getTunnels(accountId: String) async throws -> [CFTunnel] {
        try await PaginatedFetch.allPages(path: "accounts/\(accountId)/cfd_tunnel", perPage: 50)
    }

    func createTunnel(accountId: String, name: String) async throws -> CFTunnel {
        let payload: [String: Any] = ["name": name, "config_src": "cloudflare"]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/cfd_tunnel", method: "POST", body: data)
        let (tunnel, _): (CFTunnel?, ResultInfo?) = try await client.performRequest(request)
        guard let t = tunnel else { throw APIError.cloudflareError("Failed to create tunnel") }
        return t
    }

    func deleteTunnel(accountId: String, tunnelId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/cfd_tunnel/\(tunnelId)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func getTunnelConfigurations(accountId: String, tunnelId: String) async throws -> [TunnelIngressRule] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/cfd_tunnel/\(tunnelId)/configurations")
        struct TunnelConfigPayload: Codable {
            let config: TunnelConfigWrapper?
        }
        struct TunnelConfigWrapper: Codable {
            let ingress: [TunnelIngressRule]?
        }
        let (res, _): (TunnelConfigPayload?, ResultInfo?) = try await client.performRequest(request)
        // Missing result is not an empty configuration: edits PUT the whole
        // ingress list back and would wipe the real rules.
        guard let res else { throw APIError.invalidResponse }
        return res.config?.ingress ?? []
    }

    func updateTunnelConfigurations(accountId: String, tunnelId: String, ingressRules: [TunnelIngressRule]) async throws {
        // The PUT replaces the whole configuration, and TunnelIngressRule only
        // models hostname/path/service. Read the raw config first and merge, so
        // per-rule `originRequest` (noTLSVerify, httpHostHeader, timeouts, …)
        // and top-level fields such as `warp-routing` survive an edit. A failed
        // read aborts the write instead of overwriting blind.
        let path = "accounts/\(accountId)/cfd_tunnel/\(tunnelId)/configurations"
        let getRequest = try factory.createAuthenticatedRequest(path: path)
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(getRequest)
        guard let raw, let existingConfig = raw.objectValue?["config"]?.objectValue else {
            throw APIError.invalidResponse
        }
        var config = existingConfig
        let oldRules = config["ingress"]?.arrayValue ?? []

        func key(hostname: String?, path: String?) -> String {
            "\(hostname ?? "")\u{1}\(path ?? "")"
        }
        // Queue per key: duplicate hostname+path rules each keep their own
        // originRequest instead of collapsing onto the last one seen.
        var oldByKey: [String: [[String: JSONValue]]] = [:]
        for rule in oldRules {
            guard let object = rule.objectValue else { continue }
            let ruleKey = key(hostname: object["hostname"]?.stringValue, path: object["path"]?.stringValue)
            oldByKey[ruleKey, default: []].append(object)
        }

        let newRules: [JSONValue] = ingressRules.map { rule in
            let ruleKey = key(hostname: rule.hostname, path: rule.path)
            var object: [String: JSONValue] = [:]
            if var queue = oldByKey[ruleKey], !queue.isEmpty {
                object = queue.removeFirst()
                oldByKey[ruleKey] = queue
            }
            object["hostname"] = rule.hostname.map(JSONValue.string)
            object["path"] = rule.path.map(JSONValue.string)
            object["service"] = rule.service.map(JSONValue.string)
            return .object(object)
        }
        config["ingress"] = .array(newRules)
        let body = JSONValue.object(["config": .object(config)])
        let data = try JSONSerialization.data(withJSONObject: body.foundationObject)
        let request = try factory.createAuthenticatedRequest(path: path, method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }

    func getTunnelToken(accountId: String, tunnelId: String) async throws -> String? {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/cfd_tunnel/\(tunnelId)/token")
        let (token, _): (String?, ResultInfo?) = try await client.performRequest(request)
        return token
    }

    /// Lists the connectors of a tunnel and their edge connections.
    /// Docs: https://developers.cloudflare.com/api/resources/zero_trust/subresources/tunnels/subresources/cloudflared/subresources/connections/methods/get
    func getTunnelConnectors(accountId: String, tunnelId: String) async throws -> [TunnelConnector] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/cfd_tunnel/\(tunnelId)/connections")
        let (connectors, _): ([TunnelConnector]?, ResultInfo?) = try await client.performRequest(request)
        guard let connectors else { throw APIError.invalidResponse }
        return connectors
    }
}
