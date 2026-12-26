import Foundation

// MARK: - Cloudflare Tunnel (Zero Trust) Models

public struct CFTunnel: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let status: String?
    public let createdAt: String?
    public let deletedAt: String?
    public let tunnelType: String?
    public let remoteConfig: Bool?

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case createdAt = "created_at"
        case deletedAt = "deleted_at"
        case tunnelType = "tunnel_type"
        case remoteConfig = "remote_config"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Tunnel"
        self.status = try container.decodeIfPresent(String.self, forKey: .status) ?? "inactive"
        self.createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        self.deletedAt = try container.decodeIfPresent(String.self, forKey: .deletedAt)
        self.tunnelType = try container.decodeIfPresent(String.self, forKey: .tunnelType)
        self.remoteConfig = try container.decodeIfPresent(Bool.self, forKey: .remoteConfig)
    }

    public var isHealthy: Bool {
        status?.lowercased() == "healthy" || status?.lowercased() == "active"
    }

    public init(id: String, name: String, status: String? = "healthy", createdAt: String? = "2024-01-01T00:00:00Z") {
        self.id = id
        self.name = name
        self.status = status
        self.createdAt = createdAt
        self.deletedAt = nil
        self.tunnelType = "cfd_tunnel"
        self.remoteConfig = true
    }
}

/// A cloudflared connector returned by `GET /accounts/{account_id}/cfd_tunnel/{tunnel_id}/connections`.
/// The `connections` array on the tunnel object was removed on 2026-10-05; this endpoint replaces it.
public struct TunnelConnector: Codable, Identifiable, Equatable, Sendable {
    public let connectorId: String?
    public let arch: String?
    public let version: String?
    public let runAt: String?
    public let conns: [TunnelConnection]?

    public var id: String { connectorId ?? conns?.first?.clientId ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case connectorId = "id"
        case arch, version, conns
        case runAt = "run_at"
    }
}

/// One edge connection held by a connector (an entry of `conns`).
public struct TunnelConnection: Codable, Identifiable, Equatable, Sendable {
    public let connectionId: String?
    public let clientId: String?
    public let clientVersion: String?
    public let originIp: String?
    public let coloName: String?
    public let isPendingReconnect: Bool?
    public let openedAt: String?

    public var id: String { connectionId ?? clientId ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case connectionId = "id"
        case clientId = "client_id"
        case clientVersion = "client_version"
        case originIp = "origin_ip"
        case coloName = "colo_name"
        case isPendingReconnect = "is_pending_reconnect"
        case openedAt = "opened_at"
    }
}

public struct TunnelIngressRule: Codable, Identifiable, Equatable, Sendable {
    public var id: String { "\(hostname ?? "")-\(path ?? "")-\(service ?? "")" }
    public let hostname: String?
    public let path: String?
    public let service: String?

    public init(hostname: String?, path: String?, service: String?) {
        self.hostname = hostname
        self.path = path
        self.service = service
    }
}
