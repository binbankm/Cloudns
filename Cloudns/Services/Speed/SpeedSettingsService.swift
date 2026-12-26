import Foundation

/// Protocol defining Cloudflare web performance and speed optimization service
protocol SpeedSettingsServiceProtocol: Sendable {
    func getSpeedSettings(zoneId: String) async throws -> (rocketLoader: Bool, earlyHints: Bool, speedBrain: Bool, fonts: Bool, tieredCache: Bool, polish: String)
    @discardableResult
    func updateRocketLoader(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateEarlyHints(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateSpeedBrain(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateFonts(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateTieredCache(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updatePolish(zoneId: String, value: String) async throws -> String
}

/// Concrete domain service for Cloudflare web optimization
final class SpeedSettingsService: SpeedSettingsServiceProtocol {
    static let shared = SpeedSettingsService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getSpeedSettings(zoneId: String) async throws -> (rocketLoader: Bool, earlyHints: Bool, speedBrain: Bool, fonts: Bool, tieredCache: Bool, polish: String) {
        async let rl = ZoneSettingReader.read(zoneId: zoneId, "rocket_loader")
        async let eh = ZoneSettingReader.read(zoneId: zoneId, "early_hints")
        async let sb = ZoneSettingReader.read(zoneId: zoneId, "speed_brain")
        async let fn = ZoneSettingReader.read(zoneId: zoneId, "fonts")
        async let pl = ZoneSettingReader.read(zoneId: zoneId, "polish")
        async let tc = ZoneSettingReader.read(zoneId: zoneId, Self.smartTieredCacheId, path: Self.smartTieredCachePath(zoneId))
        let (rocket, hints, speedBrain, fonts, polish, tiered) = await (rl, eh, sb, fn, pl, tc)
        try ZoneSettingReader.requireAny([rocket, hints, speedBrain, fonts, polish, tiered])

        return (
            rocketLoader: rocket?.value.boolValue ?? false,
            earlyHints: hints?.value.boolValue ?? false,
            speedBrain: speedBrain?.value.boolValue ?? false,
            fonts: fonts?.value.boolValue ?? false,
            tieredCache: tiered?.value.boolValue ?? false,
            polish: polish?.value.stringValue ?? "off"
        )
    }

    @discardableResult
    func updateRocketLoader(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "rocket_loader", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateEarlyHints(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "early_hints", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateSpeedBrain(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "speed_brain", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateFonts(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "fonts", value: isOn ? "on" : "off").value.boolValue
    }

    /// Smart Tiered Cache topology (`cache/tiered_cache_smart_topology_enable`, all plans per the Cache docs).
    /// `argo/tiered_caching` is a different setting and reports editable=false on Free zones.
    static let smartTieredCacheId = "tiered_cache_smart_topology_enable"

    static func smartTieredCachePath(_ zoneId: String) -> String {
        "zones/\(zoneId)/cache/\(smartTieredCacheId)"
    }

    @discardableResult
    func updateTieredCache(zoneId: String, isOn: Bool) async throws -> Bool {
        let payload = ["value": isOn ? "on" : "off"]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: Self.smartTieredCachePath(zoneId), method: "PATCH", body: data)
        let (setting, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
        guard let setting else {
            throw APIError.cloudflareError(String(localized: "Failed to update \(Self.smartTieredCacheId)."))
        }
        return setting.value.boolValue
    }

    @discardableResult
    func updatePolish(zoneId: String, value: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "polish", value: value).value.stringValue ?? value
    }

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
