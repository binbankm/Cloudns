import Combine
import Foundation
import SwiftUI

/// What a custom cache purge matches.
enum CachePurgeTarget: String, CaseIterable, Identifiable {
    case url
    case host
    case prefix
    case tag

    var id: String { rawValue }

    /// Splits the user's input into purge values. URLs accept several values separated by
    /// commas, spaces or new lines; the other targets take the whole input as one value.
    func values(from input: String) -> [String] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        guard self == .url else { return [text] }
        return text.components(separatedBy: CharacterSet(charactersIn: ",\n ")).filter { !$0.isEmpty }
    }
}

/// Caching feature page: cache level, browser TTL, Always Online, Development Mode and purge.
@MainActor
final class CachingViewModel: BaseLoadableViewModel {
    @Published var cacheLevel: String = "basic"
    @Published var browserCacheTTL: Int = 14400
    @Published var alwaysOnline: Bool = false
    @Published var developmentMode: Bool = false
    @Published private(set) var isPurging: Bool = false

    private let cachingService: CachingServiceProtocol

    init(cachingService: CachingServiceProtocol = CachingService.shared) {
        self.cachingService = cachingService
        super.init()
    }

    func fetchSettings(zoneId: String) async {
        await executeLoadingTask {
            let res = try await self.cachingService.getCachingSettings(zoneId: zoneId)
            self.cacheLevel = res.cacheLevel
            self.browserCacheTTL = res.browserTTL
            self.alwaysOnline = res.alwaysOnline
            self.developmentMode = res.devMode
            self.hasFetchedData = true
        }
    }

    func purgeCacheEverything(zoneId: String) async {
        await runPurge(success: "Entire Cache Purged", failure: "Failed to Purge Cache") {
            try await self.cachingService.purgeEverything(zoneId: zoneId)
        }
    }

    /// Purges the values typed for `target`; returns `true` when Cloudflare accepted the request,
    /// so the page clears the input only then.
    @discardableResult
    func purge(_ target: CachePurgeTarget, input: String, zoneId: String) async -> Bool {
        let values = target.values(from: input)
        guard !values.isEmpty else { return false }
        switch target {
        case .url:
            return await runPurge(success: "Custom Cache Purged", failure: "Failed to Purge URLs") {
                try await self.cachingService.purgeCacheByURLs(zoneId: zoneId, urls: values)
            }
        case .host:
            return await runPurge(success: "Hosts Cache Purged", failure: "Failed to Purge Hosts") {
                try await self.cachingService.purgeCacheByHosts(zoneId: zoneId, hosts: values)
            }
        case .prefix:
            return await runPurge(success: "Prefixes Cache Purged", failure: "Failed to Purge Prefixes") {
                try await self.cachingService.purgeCacheByPrefixes(zoneId: zoneId, prefixes: values)
            }
        case .tag:
            return await runPurge(success: "Tags Cache Purged", failure: "Failed to Purge Tags") {
                try await self.cachingService.purgeCacheByTags(zoneId: zoneId, tags: values)
            }
        }
    }

    @discardableResult
    private func runPurge(
        success: LocalizedStringKey,
        failure: LocalizedStringKey,
        _ request: () async throws -> Void
    ) async -> Bool {
        isPurging = true
        defer { isPurging = false }
        do {
            try await request()
            ToastManager.shared.showSuccess(success)
            return true
        } catch {
            ToastManager.shared.showError(failure)
            return false
        }
    }

    func updateCacheLevel(zoneId: String, level: String) async {
        let prev = self.cacheLevel
        self.cacheLevel = level
        do {
            self.cacheLevel = try await cachingService.updateCacheLevel(zoneId: zoneId, level: level)
        } catch {
            self.cacheLevel = prev
            self.errorMessage = error.localizedDescription
        }
    }

    func updateBrowserCacheTTL(zoneId: String, ttl: Int) async {
        let prev = self.browserCacheTTL
        self.browserCacheTTL = ttl
        do {
            self.browserCacheTTL = try await cachingService.updateBrowserCacheTTL(zoneId: zoneId, ttl: ttl)
        } catch {
            self.browserCacheTTL = prev
            self.errorMessage = error.localizedDescription
        }
    }

    func updateAlwaysOnline(zoneId: String, isOn: Bool) async {
        let prev = self.alwaysOnline
        self.alwaysOnline = isOn
        do {
            self.alwaysOnline = try await cachingService.updateAlwaysOnline(zoneId: zoneId, isOn: isOn)
        } catch {
            self.alwaysOnline = prev
            self.errorMessage = error.localizedDescription
            ToastManager.shared.showError("Failed to Update Always Online")
        }
    }

    func updateDevelopmentMode(zoneId: String, isOn: Bool) async {
        let prev = self.developmentMode
        self.developmentMode = isOn
        do {
            self.developmentMode = try await cachingService.updateDevelopmentMode(zoneId: zoneId, isOn: isOn)
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("zone_details_\(zoneId)"))
            NotificationCenter.default.post(name: .zoneUpdated, object: nil, userInfo: ["zoneId": zoneId])
        } catch {
            self.developmentMode = prev
            self.errorMessage = error.localizedDescription
            ToastManager.shared.showError("Failed to Update Development Mode")
        }
    }
}
