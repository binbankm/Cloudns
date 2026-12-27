import Combine
import Foundation
import SwiftUI

/// State and actions for the quick-action tiles at the top of a zone.
@MainActor
final class ZoneQuickActionsViewModel: ObservableObject {
    enum Action: Equatable {
        case purge, developmentMode, underAttack, pause
    }

    let zoneId: String
    @Published private(set) var developmentMode: Bool?
    @Published private(set) var underAttack: Bool?
    @Published private(set) var paused: Bool
    @Published private(set) var busy: Action?

    private let caching: CachingServiceProtocol
    private let security: SecuritySettingsServiceProtocol
    private let zones: ZoneServiceProtocol
    private let defaults: UserDefaults

    /// Security level to restore when Under Attack is turned off.
    /// Cloudflare's default level is "medium", used when the previous level is not known.
    static let fallbackSecurityLevel = "medium"

    init(
        zoneId: String,
        paused: Bool,
        developmentMode: Bool?,
        caching: CachingServiceProtocol = CachingService.shared,
        security: SecuritySettingsServiceProtocol = SecuritySettingsService.shared,
        zones: ZoneServiceProtocol = ZoneService.shared,
        defaults: UserDefaults = .standard
    ) {
        self.zoneId = zoneId
        self.paused = paused
        self.developmentMode = developmentMode
        self.caching = caching
        self.security = security
        self.zones = zones
        self.defaults = defaults
    }

    private var previousLevelKey: String { "cloudns.quickActions.previousSecurityLevel.\(zoneId)" }

    func load() async {
        async let cacheSettings = try? caching.getCachingSettings(zoneId: zoneId)
        async let securitySettings = try? security.getSecuritySettings(zoneId: zoneId)
        let (cache, sec) = await (cacheSettings, securitySettings)
        if let cache { developmentMode = cache.devMode }
        if let sec {
            underAttack = sec.level == "under_attack"
            if sec.level != "under_attack" { defaults.set(sec.level, forKey: previousLevelKey) }
        }
    }

    func purgeEverything() async {
        await run(.purge) {
            try await self.caching.purgeEverything(zoneId: self.zoneId)
            ToastManager.shared.showSuccess("Cache purged")
        }
    }

    func toggleDevelopmentMode() async {
        // Unknown state (load failed) must not be treated as "off": that would turn
        // the mode ON when the user meant to turn it off. Reload once, then refuse.
        if developmentMode == nil { await load() }
        guard let current = developmentMode else {
            ToastManager.shared.showError("Couldn't load the current value. Pull to refresh.")
            HapticManager.notification(.error)
            return
        }
        let target = !current
        await run(.developmentMode) {
            try await self.caching.updateDevelopmentMode(zoneId: self.zoneId, isOn: target)
            self.developmentMode = target
        }
    }

    func toggleUnderAttack() async {
        if underAttack == nil { await load() }
        guard let current = underAttack else {
            ToastManager.shared.showError("Couldn't load the current value. Pull to refresh.")
            HapticManager.notification(.error)
            return
        }
        let enable = !current
        let level = enable ? "under_attack" : restoreLevel()
        await run(.underAttack) {
            try await self.security.updateSecurityLevel(zoneId: self.zoneId, level: level)
            self.underAttack = enable
        }
    }

    func togglePause() async {
        let target = !paused
        await run(.pause) {
            try await self.zones.pauseZone(zoneId: self.zoneId, paused: target)
            self.paused = target
            NotificationCenter.default.post(name: .zoneUpdated, object: nil, userInfo: ["zoneId": self.zoneId])
        }
    }

    /// Level that Under Attack should hand back to; never "under_attack" itself.
    func restoreLevel() -> String {
        guard let stored = defaults.string(forKey: previousLevelKey), !stored.isEmpty, stored != "under_attack" else {
            return Self.fallbackSecurityLevel
        }
        return stored
    }

    private func run(_ action: Action, _ work: @escaping () async throws -> Void) async {
        guard busy == nil else { return }
        busy = action
        defer { busy = nil }
        do {
            try await work()
            HapticManager.notification(.success)
        } catch is CancellationError {
            return
        } catch {
            HapticManager.notification(.error)
            ToastManager.shared.showError(raw: APIError.formatCloudflareError(error.localizedDescription))
        }
    }
}
