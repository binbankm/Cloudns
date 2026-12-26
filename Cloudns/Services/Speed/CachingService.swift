import Foundation

private struct PurgeCacheResponse: Codable, Sendable {
    let id: String?
}

/// Protocol defining Cloudflare edge cache and purge domain service
protocol CachingServiceProtocol: Sendable {
    func getCachingSettings(zoneId: String) async throws -> (cacheLevel: String, browserTTL: Int, alwaysOnline: Bool, devMode: Bool)
    @discardableResult
    func updateCacheLevel(zoneId: String, level: String) async throws -> String
    @discardableResult
    func updateBrowserCacheTTL(zoneId: String, ttl: Int) async throws -> Int
    @discardableResult
    func updateAlwaysOnline(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateDevelopmentMode(zoneId: String, isOn: Bool) async throws -> Bool
    func purgeEverything(zoneId: String) async throws
    func purgeFiles(zoneId: String, files: [String]) async throws
    func purgeCacheByURLs(zoneId: String, urls: [String]) async throws
    func purgeCacheByHosts(zoneId: String, hosts: [String]) async throws
    func purgeCacheByPrefixes(zoneId: String, prefixes: [String]) async throws
    func purgeCacheByTags(zoneId: String, tags: [String]) async throws
}

/// Concrete domain service for Cloudflare edge cache management
final class CachingService: CachingServiceProtocol {
    static let shared = CachingService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getCachingSettings(zoneId: String) async throws -> (cacheLevel: String, browserTTL: Int, alwaysOnline: Bool, devMode: Bool) {
        async let cl = ZoneSettingReader.read(zoneId: zoneId, "cache_level")
        async let bt = ZoneSettingReader.read(zoneId: zoneId, "browser_cache_ttl")
        async let ao = ZoneSettingReader.read(zoneId: zoneId, "always_online")
        async let dm = ZoneSettingReader.read(zoneId: zoneId, "development_mode")
        let (cacheLevel, browserTTL, alwaysOnline, devMode) = await (cl, bt, ao, dm)
        try ZoneSettingReader.requireAny([cacheLevel, browserTTL, alwaysOnline, devMode])

        return (
            cacheLevel: cacheLevel?.value.stringValue ?? "aggressive",
            browserTTL: browserTTL?.value.intValue ?? 14400,
            alwaysOnline: alwaysOnline?.value.boolValue ?? true,
            devMode: devMode?.value.boolValue ?? false
        )
    }

    @discardableResult
    func updateCacheLevel(zoneId: String, level: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "cache_level", value: level).value.stringValue ?? level
    }

    @discardableResult
    func updateBrowserCacheTTL(zoneId: String, ttl: Int) async throws -> Int {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "browser_cache_ttl", value: ttl).value.intValue ?? ttl
    }

    @discardableResult
    func updateAlwaysOnline(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "always_online", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateDevelopmentMode(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "development_mode", value: isOn ? "on" : "off").value.boolValue
    }

    func purgeEverything(zoneId: String) async throws {
        let payload = ["purge_everything": true]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        let (_, _): (PurgeCacheResponse?, ResultInfo?) = try await client.performRequest(request)
    }

    func purgeFiles(zoneId: String, files: [String]) async throws {
        let payload = ["files": files]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        let (_, _): (PurgeCacheResponse?, ResultInfo?) = try await client.performRequest(request)
    }

    func purgeCacheByURLs(zoneId: String, urls: [String]) async throws {
        try await purgeFiles(zoneId: zoneId, files: urls)
    }

    func purgeCacheByHosts(zoneId: String, hosts: [String]) async throws {
        let payload = ["hosts": hosts]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        let (_, _): (PurgeCacheResponse?, ResultInfo?) = try await client.performRequest(request)
    }

    func purgeCacheByPrefixes(zoneId: String, prefixes: [String]) async throws {
        let payload = ["prefixes": prefixes]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        let (_, _): (PurgeCacheResponse?, ResultInfo?) = try await client.performRequest(request)
    }

    func purgeCacheByTags(zoneId: String, tags: [String]) async throws {
        let payload = ["tags": tags]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/purge_cache", method: "POST", body: data)
        let (_, _): (PurgeCacheResponse?, ResultInfo?) = try await client.performRequest(request)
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
