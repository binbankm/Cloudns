import Combine
import Foundation
import Security
import SwiftUI

@MainActor
final class AccountManager: ObservableObject {
    static let shared = AccountManager()

    @Published var accountEmails: [String] = []

    /// Backward-compatibility accessor for account list without exposing keys in memory
    @available(*, deprecated, renamed: "accountEmails")
    public var accounts: [String: String] {
        var dict: [String: String] = [:]
        for email in accountEmails {
            dict[email] = ""
        }
        return dict
    }

    @AppStorage(AppStorageKey.activeAccountEmail) var activeEmail: String = ""
    @AppStorage(AppStorageKey.isLoggedIn) var isLoggedIn: Bool = false

    private let serviceName = AppStorageKey.keychainService

    private init() {
        handleFirstLaunchAfterInstallIfNeeded()
        migrateLegacyAccountIfNeeded()
        loadAccounts()
    }

    private func handleFirstLaunchAfterInstallIfNeeded() {
        let hasRunKey = AppStorageKey.hasRunBeforeAppInstallation
        if !UserDefaults.standard.bool(forKey: hasRunKey) {
            // App was newly installed or re-installed after being deleted
            // Wipe stale residual keychain records from past installs
            let wipeStatus = KeychainHelper.standard.deleteAll(service: serviceName)
            KeychainHelper.standard.delete(service: serviceName, account: "email")
            KeychainHelper.standard.delete(service: serviceName, account: "apiKey")
            let wiped = wipeStatus == errSecSuccess || wipeStatus == errSecItemNotFound

            // Wipe local cached history, widget snapshots, SWR caches and AppLock
            RecentZonesManager.shared.clearAllAccounts()
            FavoriteZonesManager.shared.clearAllAccounts()
            WidgetDataStore.shared.clearAll()

            self.activeEmail = ""
            self.isLoggedIn = false
            self.accountEmails = []

            UserDefaults.standard.set(false, forKey: AppStorageKey.isLoggedIn)
            UserDefaults.standard.set("", forKey: AppStorageKey.activeAccountEmail)
            UserDefaults.standard.set(false, forKey: AppStorageKey.isAppLockEnabled)
            UserDefaults.standard.set(false, forKey: AppStorageKey.hasSeenOnboarding)
            // Only mark the wipe done when it really happened; a locked keychain
            // must retry on the next launch instead of keeping stale credentials.
            if wiped {
                UserDefaults.standard.set(true, forKey: hasRunKey)
            }

            Task {
                await SWRCacheStore.shared.clearAll()
                await CacheManager.shared.clearAllCaches()
            }
        }
    }

    func loadAccounts() {
        #if DEBUG
        if DemoMode.isEnabled {
            accountEmails = [DemoMode.email]
            activeEmail = DemoMode.email
            isLoggedIn = true
            return
        }
        #endif
        // Names only: listing accounts must not pull every API key into memory.
        let (names, status) = KeychainHelper.standard.readAccounts(service: serviceName)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            // Keychain locked/unavailable is not "logged out": keep the current
            // state instead of clearing the active account on a transient failure.
            return
        }
        // Legacy migration leftovers are not accounts.
        self.accountEmails = names.filter { $0 != "email" && $0 != "apiKey" }.sorted()

        // Ensure activeEmail is valid
        if !activeEmail.isEmpty, !accountEmails.contains(activeEmail) {
            // Active email no longer exists in Keychain
            if let first = accountEmails.first {
                activeEmail = first
            } else {
                activeEmail = ""
                isLoggedIn = false
            }
        }

        // If logged in but no active email, try to set one
        if activeEmail.isEmpty, let first = accountEmails.first {
            activeEmail = first
            isLoggedIn = true
        }
    }

    /// Stores the credential and signs in. Returns `false` (and changes nothing)
    /// when the Keychain write fails, so a login never reports success without
    /// a stored key.
    @discardableResult
    func addAccount(email: String, apiKey: String) -> Bool {
        // The email becomes a Keychain account, a defaults key suffix and part of
        // widget file names; path separators / controls have no place in it.
        guard !email.isEmpty, !apiKey.isEmpty,
              email.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\").union(.controlCharacters).union(.whitespaces)) == nil,
              apiKey.rangeOfCharacter(from: .controlCharacters) == nil else {
            return false
        }
        guard KeychainHelper.standard.saveString(apiKey, service: serviceName, account: email) == errSecSuccess else {
            return false
        }
        activeEmail = email
        isLoggedIn = true
        WidgetDataStore.shared.syncActiveAccount(email)
        loadAccounts()
        return true
    }

    func switchAccount(to email: String) {
        guard accountEmails.contains(email),
              KeychainHelper.standard.readString(service: serviceName, account: email) != nil else { return }
        activeEmail = email
        isLoggedIn = true
        WidgetDataStore.shared.syncActiveAccount(email)
        HapticManager.impact(.medium)
        NotificationCenter.default.post(name: .accountSwitched, object: nil)
    }

    /// Returns `false` when the credential could not be deleted; the account
    /// then stays listed instead of pretending to be removed.
    @discardableResult
    func removeAccount(email: String) -> Bool {
        let status = KeychainHelper.standard.delete(service: serviceName, account: email)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            return false
        }
        loadAccounts() // This will also handle fallback if the active account was deleted
        if accountEmails.isEmpty {
            RecentZonesManager.shared.clearAllAccounts()
            FavoriteZonesManager.shared.clearAllAccounts()
            WidgetDataStore.shared.clearAll()
            Task {
                await SWRCacheStore.shared.clearAll()
                await CacheManager.shared.clearAllCaches()
            }
        }
        NotificationCenter.default.post(name: .accountSwitched, object: nil)
        return true
    }

    /// Returns `false` when any credential survived deletion; the signed-in
    /// state is then kept rather than reporting a logout that did not happen.
    @discardableResult
    func logoutAll() -> Bool {
        var deleted = true
        for email in accountEmails {
            let status = KeychainHelper.standard.delete(service: serviceName, account: email)
            if status != errSecSuccess && status != errSecItemNotFound { deleted = false }
        }
        let wipeStatus = KeychainHelper.standard.deleteAll(service: serviceName)
        if wipeStatus != errSecSuccess && wipeStatus != errSecItemNotFound { deleted = false }
        KeychainHelper.standard.delete(service: serviceName, account: "email")
        KeychainHelper.standard.delete(service: serviceName, account: "apiKey")
        guard deleted else {
            loadAccounts()
            return false
        }

        RecentZonesManager.shared.clearAllAccounts()
        FavoriteZonesManager.shared.clearAllAccounts()
        WidgetDataStore.shared.clearAll()

        activeEmail = ""
        isLoggedIn = false
        accountEmails.removeAll()

        UserDefaults.standard.set(false, forKey: AppStorageKey.isLoggedIn)
        UserDefaults.standard.set("", forKey: AppStorageKey.activeAccountEmail)
        UserDefaults.standard.set(false, forKey: AppStorageKey.isAppLockEnabled)

        Task {
            await SWRCacheStore.shared.clearAll()
            await CacheManager.shared.clearAllCaches()
        }

        NotificationCenter.default.post(name: .accountSwitched, object: nil)
        NotificationCenter.default.post(name: .localCachePurged, object: nil)
        return true
    }

    // Legacy migration
    func migrateLegacyAccountIfNeeded() {
        // If there's an old setup where account is "email" and "apiKey"
        if let oldEmail = KeychainHelper.standard.readString(service: serviceName, account: "email"),
           let oldKey = KeychainHelper.standard.readString(service: serviceName, account: "apiKey") {
            // It's a valid legacy format, migrate it to the new format.
            // Only drop the legacy copy once the new one is really stored.
            guard KeychainHelper.standard.saveString(oldKey, service: serviceName, account: oldEmail) == errSecSuccess else {
                return
            }

            // Delete legacy keys
            KeychainHelper.standard.delete(service: serviceName, account: "email")
            KeychainHelper.standard.delete(service: serviceName, account: "apiKey")

            // Set active
            self.activeEmail = oldEmail
            self.isLoggedIn = true
        }
    }
}
