import Foundation

/// Protocol defining Cloudflare Zone domain service
protocol ZoneServiceProtocol: Sendable {
    func getZones(page: Int, perPage: Int, name: String?, status: String?, accountId: String?) async throws -> ([Zone], ResultInfo?)
    func getAccounts() async throws -> [Account]
    func getZoneDetails(zoneId: String) async throws -> Zone
    func createZone(name: String, accountId: String, jumpStart: Bool) async throws -> Zone
    func deleteZone(zoneId: String) async throws -> String
    func updateZoneStatus(zoneId: String, paused: Bool) async throws
    func pauseZone(zoneId: String, paused: Bool) async throws
    func purgeCache(zoneId: String) async throws
    func rerunActivationCheck(zoneId: String) async throws
    func getAuditLogs(accountId: String) async throws -> [AuditLog]
}

extension ZoneServiceProtocol {
    func getZones(page: Int = 1, perPage: Int = 50, name: String? = nil, status: String? = nil) async throws -> ([Zone], ResultInfo?) {
        try await getZones(page: page, perPage: perPage, name: name, status: status, accountId: nil)
    }
}

/// Concrete domain service for Cloudflare Zone management
final class ZoneService: ZoneServiceProtocol {
    static let shared = ZoneService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    /// Lists zones. `accountId` limits the list to one account (`account.id` filter of List Zones,
    /// developers.cloudflare.com/api/resources/zones/methods/list); `nil` lists every account the key can see.
    func getZones(page: Int = 1, perPage: Int = 50, name: String? = nil, status: String? = nil, accountId: String? = nil) async throws -> ([Zone], ResultInfo?) {
        var queryItems = [
            URLQueryItem(name: "page", value: "\(page)"),
            URLQueryItem(name: "per_page", value: "\(perPage)"),
            URLQueryItem(name: "order", value: "name"),
            URLQueryItem(name: "direction", value: "asc")
        ]
        if let name = name, !name.isEmpty {
            queryItems.append(URLQueryItem(name: "name", value: name))
        }
        if let status = status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let accountId, !accountId.isEmpty {
            queryItems.append(URLQueryItem(name: "account.id", value: accountId))
        }

        let request = try factory.createAuthenticatedRequest(path: "zones", queryItems: queryItems)
        let (zones, resultInfo): ([Zone]?, ResultInfo?) = try await client.performRequest(request)
        return (zones ?? [], resultInfo)
    }

    /// Fetches account list
    func getAccounts() async throws -> [Account] {
        let request = try factory.createAuthenticatedRequest(path: "accounts")
        let (accounts, _): ([Account]?, ResultInfo?) = try await client.performRequest(request)
        return accounts ?? []
    }

    /// Fetches single zone details
    func getZoneDetails(zoneId: String) async throws -> Zone {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)")
        let (zone, _): (Zone?, ResultInfo?) = try await client.performRequest(request)
        guard let zone = zone else {
            throw APIError.cloudflareError("Zone details not found.")
        }
        return zone
    }

    /// Creates new zone
    func createZone(name: String, accountId: String, jumpStart: Bool = false) async throws -> Zone {
        let payload: [String: Any] = [
            "name": name,
            "account": ["id": accountId],
            "jump_start": jumpStart,
            "type": "full"
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones", method: "POST", body: data)
        let (zone, _): (Zone?, ResultInfo?) = try await client.performRequest(request)
        guard let zone = zone else {
            throw APIError.cloudflareError("Failed to create Zone.")
        }
        return zone
    }

    /// Deletes zone
    func deleteZone(zoneId: String) async throws -> String {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)", method: "DELETE")
        struct DeleteResult: Codable { let id: String }
        let (res, _): (DeleteResult?, ResultInfo?) = try await client.performRequest(request)
        return res?.id ?? zoneId
    }

    /// Pauses or resumes zone
    func updateZoneStatus(zoneId: String, paused: Bool) async throws {
        let payload = ["paused": paused]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)", method: "PATCH", body: data)
        let (_, _): (Zone?, ResultInfo?) = try await client.performRequest(request)
    }

    func pauseZone(zoneId: String, paused: Bool) async throws {
        try await updateZoneStatus(zoneId: zoneId, paused: paused)
    }

    /// Purges all cached assets (Purge Everything)
    func purgeCache(zoneId: String) async throws {
        let payload = ["purge_everything": true]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        struct PurgeResult: Codable { let id: String? }
        let (_, _): (PurgeResult?, ResultInfo?) = try await client.performRequest(request)
    }

    /// Triggers a new activation check for a pending zone.
    /// `PUT /zones/{zone_id}/activation_check` — developers.cloudflare.com/api/resources/zones/subresources/activation_check/methods/trigger
    /// Cloudflare allows it every 5 minutes for paid zones and every hour for Free zones.
    func rerunActivationCheck(zoneId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/activation_check", method: "PUT")
        struct ActivationCheckResult: Codable { let id: String? }
        let (_, _): (ActivationCheckResult?, ResultInfo?) = try await client.performRequest(request)
    }

    /// Fetches account audit logs
    func getAuditLogs(accountId: String) async throws -> [AuditLog] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/audit_logs")
        let (logs, _): ([AuditLog]?, ResultInfo?) = try await client.performRequest(request)
        return logs ?? []
    }
}
