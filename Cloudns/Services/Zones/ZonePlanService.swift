import Foundation

/// Reads plan-related information for a zone.
protocol ZonePlanServiceProtocol: Sendable {
    /// `GET /zones/{zone_id}/subscription` (needs Billing Read; the Global API Key has it).
    func fetchSubscription(zoneId: String) async -> ZoneSubscriptionLookup
    /// `GET /zones/{zone_id}/settings` mapped to `[setting id: editable]`.
    /// Official field: "Whether or not this setting can be modified for this zone (based on your Cloudflare plan level)".
    /// https://developers.cloudflare.com/api/zones/settings/methods/get/ (checked 2026-12-24)
    func fetchSettingEditability(zoneId: String) async throws -> [String: Bool]
}

final class ZonePlanService: ZonePlanServiceProtocol {
    static let shared = ZonePlanService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func fetchSubscription(zoneId: String) async -> ZoneSubscriptionLookup {
        do {
            let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/subscription")
            let (data, response) = try await client.performRawRequest(request)
            return ZoneSubscriptionLookup.parse(data: data, statusCode: response.statusCode)
        } catch {
            return .unavailable
        }
    }

    func fetchSettingEditability(zoneId: String) async throws -> [String: Bool] {
        struct SettingEditability: Codable, Sendable {
            let id: String
            let editable: Bool?
        }
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings")
        let (items, _): ([SettingEditability]?, ResultInfo?) = try await client.performRequest(request)
        var map: [String: Bool] = [:]
        for item in items ?? [] {
            if let editable = item.editable {
                map[item.id] = editable
            }
        }
        return map
    }
}
