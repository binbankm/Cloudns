import Foundation

// MARK: - AppStorage & UserDefaults Keys

public enum AppStorageKey: Sendable {
    public nonisolated static let isLoggedIn = "isLoggedIn"
    public nonisolated static let activeAccountEmail = "activeAccountEmail"
    public nonisolated static let hasSeenOnboarding = "hasSeenOnboarding"
    public nonisolated static let isAppLockEnabled = "isAppLockEnabled"
    public nonisolated static let autoLockTimeout = "autoLockTimeout"
    public nonisolated static let lastBackgroundTime = "lastBackgroundTime"
    public nonisolated static let themePreference = "themePreference"
    public nonisolated static let themeColor = "themeColor"
    public nonisolated static let appLanguage = "appLanguage"
    public nonisolated static let hapticsEnabled = "hapticsEnabled"
    public nonisolated static let hasRunBeforeAppInstallation = "hasRunBeforeAppInstallation"
    public nonisolated static let keychainService = "com.cloudflare.api"
    public nonisolated static let recentZoneIds = "cloudns.recent.zone.ids"
    /// Local Tools-tab usage log (`ToolUsageLog`, JSON).
    public nonisolated static let toolUsageLog = "cloudns.tool.usage.log"
}

// MARK: - Type-Safe Notifications

public extension Notification.Name {
    nonisolated static let zoneDeleted = Notification.Name("com.cloudns.zoneDeleted")
    nonisolated static let zoneCreated = Notification.Name("com.cloudns.zoneCreated")
    nonisolated static let zoneUpdated = Notification.Name("com.cloudns.zoneUpdated")
    nonisolated static let developerResourceMutated = Notification.Name("com.cloudns.developerResourceMutated")
    nonisolated static let recentZonesDidUpdate = Notification.Name("com.cloudns.recentZonesDidUpdate")
    nonisolated static let accountSwitched = Notification.Name("com.cloudns.accountSwitched")
    /// Posted when the user picks another Cloudflare account under the same login.
    nonisolated static let cloudflareAccountChanged = Notification.Name("com.cloudns.cloudflareAccountChanged")
    nonisolated static let appWillEnterForeground = Notification.Name("com.cloudns.appWillEnterForeground")
    nonisolated static let localCachePurged = Notification.Name("com.cloudns.localCachePurged")
}
