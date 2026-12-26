import Foundation

/// Protocol defining Cloudflare Scrape Shield privacy protection service
protocol ScrapeShieldServiceProtocol: Sendable {
    func getScrapeShieldSettings(zoneId: String) async throws -> (emailObfuscation: String, hotlinkProtection: String)
    func updateScrapeShieldSetting(zoneId: String, settingId: String, value: String) async throws
}

/// Concrete domain service for Cloudflare Scrape Shield
final class ScrapeShieldService: ScrapeShieldServiceProtocol {
    static let shared = ScrapeShieldService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getScrapeShieldSettings(zoneId: String) async throws -> (emailObfuscation: String, hotlinkProtection: String) {
        async let e = ZoneSettingReader.read(zoneId: zoneId, "email_obfuscation")
        async let h = ZoneSettingReader.read(zoneId: zoneId, "hotlink_protection")
        let (email, hotlink) = await (e, h)
        try ZoneSettingReader.requireAny([email, hotlink])

        return (
            emailObfuscation: email?.value.stringValue ?? "off",
            hotlinkProtection: hotlink?.value.stringValue ?? "off"
        )
    }

    func updateScrapeShieldSetting(zoneId: String, settingId: String, value: String) async throws {
        let payload = ["value": value]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings/\(settingId)", method: "PATCH", body: data)
        let (_, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
    }
}
