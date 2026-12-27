import Foundation

/// Protocol defining Cloudflare domain security and defense service
protocol SecuritySettingsServiceProtocol: Sendable {
    func getSecuritySettings(zoneId: String) async throws -> (level: String, challengeTTL: Int, browserCheck: Bool, botFightMode: Bool)
    @discardableResult
    func updateSecurityLevel(zoneId: String, level: String) async throws -> String
    @discardableResult
    func updateChallengeTTL(zoneId: String, ttl: Int) async throws -> Int
    @discardableResult
    func updateBrowserCheck(zoneId: String, isOn: Bool) async throws -> Bool
    func updateBotFightMode(zoneId: String, isOn: Bool) async throws
}

/// Concrete domain service for Cloudflare domain security
final class SecuritySettingsService: SecuritySettingsServiceProtocol {
    static let shared = SecuritySettingsService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    // MARK: - General Security Settings

    func getBotManagement(zoneId: String) async throws -> BotManagementConfig? {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/bot_management")
        let (config, _): (BotManagementConfig?, ResultInfo?) = try await client.performRequest(request)
        return config
    }

    func getSecuritySettings(zoneId: String) async throws -> (level: String, challengeTTL: Int, browserCheck: Bool, botFightMode: Bool) {
        var secLevel: ZoneSetting?
        var ttl: ZoneSetting?
        var browser: ZoneSetting?

        // Each setting is read individually: bulk `GET /zones/{id}/settings` is deprecated.
        do {
            async let sec = ZoneSettingReader.read(zoneId: zoneId, "security_level")
            async let t = ZoneSettingReader.read(zoneId: zoneId, "challenge_ttl")
            async let b = ZoneSettingReader.read(zoneId: zoneId, "browser_check")
            let (resSec, resT, resB) = await (sec, t, b)
            secLevel = resSec
            ttl = resT
            browser = resB
            try ZoneSettingReader.requireAny([resSec, resT, resB])
        }

        let botConfig = try? await getBotManagement(zoneId: zoneId)
        let botFightMode = botConfig?.fight_mode ?? false

        return (
            level: secLevel?.value.stringValue ?? "medium",
            challengeTTL: ttl?.value.intValue ?? 1800,
            browserCheck: browser?.value.boolValue ?? true,
            botFightMode: botFightMode
        )
    }

    @discardableResult
    func updateSecurityLevel(zoneId: String, level: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "security_level", value: level).value.stringValue ?? level
    }

    @discardableResult
    func updateChallengeTTL(zoneId: String, ttl: Int) async throws -> Int {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "challenge_ttl", value: ttl).value.intValue ?? ttl
    }

    @discardableResult
    func updateBrowserCheck(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "browser_check", value: isOn ? "on" : "off").value.boolValue
    }

    func updateBotFightMode(zoneId: String, isOn: Bool) async throws {
        let payload: [String: Any] = ["fight_mode": isOn]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/bot_management", method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }

    // MARK: - Generic Setting Helpers

    private func updateSetting(zoneId: String, settingName: String, value: Any) async throws -> ZoneSetting {
        let payload = ["value": value]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings/\(settingName)", method: "PATCH", body: data)
        let (setting, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
        guard let s = setting else {
            throw APIError.cloudflareError(String(localized: "Failed to update \(settingName)."))
        }
        return s
    }
}
