import Foundation

struct NetworkSettings: Sendable {
    let ipv6: Bool
    let websockets: Bool
    let http2: Bool
    let http3: Bool
    let ipGeolocation: Bool
    let originMaxHttpVersion: String
    let h2Prioritization: String
    let originErrorPagePassThru: Bool
}

/// Protocol defining Cloudflare network protocol and connectivity options service
protocol NetworkSettingsServiceProtocol: Sendable {
    func getNetworkSettings(zoneId: String) async throws -> NetworkSettings
    @discardableResult
    func updateIPv6(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateWebsockets(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateHTTP2(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateHTTP3(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateIPGeolocation(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateOriginMaxHTTPVersion(zoneId: String, version: String) async throws -> String
    @discardableResult
    func updateH2Prioritization(zoneId: String, value: String) async throws -> String
    @discardableResult
    func updateOriginErrorPagePassThru(zoneId: String, isOn: Bool) async throws -> Bool
}

/// Concrete domain service for Cloudflare network protocols
final class NetworkSettingsService: NetworkSettingsServiceProtocol {
    static let shared = NetworkSettingsService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getNetworkSettings(zoneId: String) async throws -> NetworkSettings {
        async let v6 = ZoneSettingReader.read(zoneId: zoneId, "ipv6")
        async let ws = ZoneSettingReader.read(zoneId: zoneId, "websockets")
        async let h2 = ZoneSettingReader.read(zoneId: zoneId, "http2")
        async let h3 = ZoneSettingReader.read(zoneId: zoneId, "http3")
        async let geo = ZoneSettingReader.read(zoneId: zoneId, "ip_geolocation")
        async let om = ZoneSettingReader.read(zoneId: zoneId, "origin_max_http_version")
        async let h2p = ZoneSettingReader.read(zoneId: zoneId, "h2_prioritization")
        async let oept = ZoneSettingReader.read(zoneId: zoneId, "origin_error_page_pass_thru")
        let (ipv6, websockets, http2, http3, ipGeo, originMax, h2Prio, originPassThru) =
            await (v6, ws, h2, h3, geo, om, h2p, oept)
        try ZoneSettingReader.requireAny([ipv6, websockets, http2, http3, ipGeo, originMax, h2Prio, originPassThru])

        return NetworkSettings(
            ipv6: (ipv6?.value.stringValue ?? "off") == "on",
            websockets: (websockets?.value.stringValue ?? "off") == "on",
            http2: (http2?.value.stringValue ?? "off") == "on",
            http3: (http3?.value.stringValue ?? "off") == "on",
            ipGeolocation: (ipGeo?.value.stringValue ?? "off") == "on",
            originMaxHttpVersion: originMax?.value.stringValue ?? "2",
            // "on" / "off" / "custom" (Workers fine control).
            h2Prioritization: h2Prio?.value.stringValue ?? "off",
            originErrorPagePassThru: (originPassThru?.value.stringValue ?? "off") == "on"
        )
    }

    @discardableResult
    func updateIPv6(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "ipv6", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateWebsockets(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "websockets", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateHTTP2(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "http2", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateHTTP3(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "http3", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateIPGeolocation(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "ip_geolocation", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateOriginMaxHTTPVersion(zoneId: String, version: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "origin_max_http_version", value: version).value.stringValue ?? version
    }

    @discardableResult
    func updateH2Prioritization(zoneId: String, value: String) async throws -> String {
        try await updateSetting(zoneId: zoneId, settingName: "h2_prioritization", value: value).value.stringValue ?? value
    }

    @discardableResult
    func updateOriginErrorPagePassThru(zoneId: String, isOn: Bool) async throws -> Bool {
        try await updateSetting(zoneId: zoneId, settingName: "origin_error_page_pass_thru", value: isOn ? "on" : "off").value.boolValue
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
