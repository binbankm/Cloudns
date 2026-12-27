import Foundation

/// Zone-level DNS settings (`zones/{zone_id}/dns_settings`).
protocol ZoneDNSSettingsServiceProtocol: Sendable {
    func getZoneDNSSettings(zoneId: String) async throws -> JSONValue
    func updateZoneDNSSettings(zoneId: String, body: JSONValue) async throws -> JSONValue
}

final class ZoneDNSSettingsService: ZoneDNSSettingsServiceProtocol {
    static let shared = ZoneDNSSettingsService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getZoneDNSSettings(zoneId: String) async throws -> JSONValue {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/dns_settings")
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        guard let raw else { throw APIError.cloudflareError("DNS settings unavailable in response") }
        return raw
    }

    func updateZoneDNSSettings(zoneId: String, body: JSONValue) async throws -> JSONValue {
        let data = try JSONSerialization.data(withJSONObject: body.foundationObject)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/dns_settings", method: "PATCH", body: data)
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        guard let raw else { throw APIError.cloudflareError("Failed to update DNS settings.") }
        return raw
    }
}
