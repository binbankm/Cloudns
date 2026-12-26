import Foundation

/// Protocol defining Cloudflare network protocol and connectivity options service
protocol NetworkSettingsServiceProtocol: Sendable {
    func getNetworkSettings(zoneId: String) async throws -> (ipv6: Bool, websockets: Bool, http2: Bool, http3: Bool, ipGeolocation: Bool, originMaxHttpVersion: String)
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
    func getSecurityHeader(zoneId: String) async throws -> (enabled: Bool, maxAge: Int, includeSubdomains: Bool, preload: Bool, nosniff: Bool)
    func updateSecurityHeader(zoneId: String, enabled: Bool, maxAge: Int, includeSubdomains: Bool, preload: Bool, nosniff: Bool) async throws
}

/// Concrete domain service for Cloudflare network protocols
final class NetworkSettingsService: NetworkSettingsServiceProtocol {
    static let shared = NetworkSettingsService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getNetworkSettings(zoneId: String) async throws -> (ipv6: Bool, websockets: Bool, http2: Bool, http3: Bool, ipGeolocation: Bool, originMaxHttpVersion: String) {
        async let v6 = ZoneSettingReader.read(zoneId: zoneId, "ipv6")
        async let ws = ZoneSettingReader.read(zoneId: zoneId, "websockets")
        async let h2 = ZoneSettingReader.read(zoneId: zoneId, "http2")
        async let h3 = ZoneSettingReader.read(zoneId: zoneId, "http3")
        async let geo = ZoneSettingReader.read(zoneId: zoneId, "ip_geolocation")
        async let om = ZoneSettingReader.read(zoneId: zoneId, "origin_max_http_version")
        let (ipv6, websockets, http2, http3, ipGeo, originMax) = await (v6, ws, h2, h3, geo, om)
        try ZoneSettingReader.requireAny([ipv6, websockets, http2, http3, ipGeo, originMax])

        return (
            ipv6: (ipv6?.value.stringValue ?? "off") == "on",
            websockets: (websockets?.value.stringValue ?? "off") == "on",
            http2: (http2?.value.stringValue ?? "off") == "on",
            http3: (http3?.value.stringValue ?? "off") == "on",
            ipGeolocation: (ipGeo?.value.stringValue ?? "off") == "on",
            originMaxHttpVersion: originMax?.value.stringValue ?? "2"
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

    func getSecurityHeader(zoneId: String) async throws -> (enabled: Bool, maxAge: Int, includeSubdomains: Bool, preload: Bool, nosniff: Bool) {
        guard let s = await ZoneSettingReader.read(zoneId: zoneId, "security_header") else {
            throw APIError.cloudflareError(String(localized: "Couldn't load these settings. Check your connection and permissions, then try again."))
        }
        return (
            enabled: s.value.boolValue,
            maxAge: 0,
            includeSubdomains: false,
            preload: false,
            nosniff: false
        )
    }

    func updateSecurityHeader(zoneId: String, enabled: Bool, maxAge: Int, includeSubdomains: Bool, preload: Bool, nosniff: Bool) async throws {
        let payload: [String: Any] = [
            "value": [
                "strict_transport_security": [
                    "enabled": enabled,
                    "max_age": maxAge,
                    "include_subdomains": includeSubdomains,
                    "preload": preload,
                    "nosniff": nosniff
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings/security_header", method: "PATCH", body: data)
        let (_, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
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
