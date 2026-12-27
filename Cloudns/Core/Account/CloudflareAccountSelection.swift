import Foundation

// MARK: - CloudflareAccountSelection

/// The single place that remembers which Cloudflare account is in use.
///
/// One Global API Key login can reach several Cloudflare accounts (`GET /accounts`,
/// https://developers.cloudflare.com/api/resources/accounts/methods/list/). The choice is stored
/// per login email, so switching logins never reuses another login's account ID. Every screen that
/// needs an account ID resolves it through here instead of taking `accounts.first`.
enum CloudflareAccountSelection {
    nonisolated static let keyPrefix = "cloudns.selectedCloudflareAccountId."

    nonisolated static func storageKey(forLogin email: String) -> String {
        let login = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return keyPrefix + (login.isEmpty ? "default" : login)
    }

    nonisolated static func currentLogin(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
    }

    /// The stored account ID for the current login, `nil` when nothing was chosen yet.
    nonisolated static func storedAccountId(in defaults: UserDefaults = .standard) -> String? {
        let value = defaults.string(forKey: storageKey(forLogin: currentLogin(in: defaults)))
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    nonisolated static func store(accountId: String, in defaults: UserDefaults = .standard) {
        defaults.set(accountId, forKey: storageKey(forLogin: currentLogin(in: defaults)))
    }

    /// The stored account when it is still in the list, otherwise the first account.
    nonisolated static func resolve(_ accounts: [Account], storedId: String?) -> Account? {
        if let storedId, let match = accounts.first(where: { $0.id == storedId }) {
            return match
        }
        return accounts.first
    }

    /// Account used to filter account-wide lists such as zones: the selected account when the login
    /// can reach more than one account, otherwise `nil` (no filter, nothing to choose from).
    nonisolated static func filterAccountId(for accounts: [Account], storedId: String?) -> String? {
        guard showsSwitcher(for: accounts) else { return nil }
        return resolve(accounts, storedId: storedId)?.id
    }

    /// Whether the dashboard should offer a switcher (more than one account).
    nonisolated static func showsSwitcher(for accounts: [Account]) -> Bool {
        accounts.count > 1
    }

    /// Stores the choice and tells every account-scoped screen to reload.
    @MainActor
    static func select(_ account: Account) {
        guard storedAccountId() != account.id else { return }
        store(accountId: account.id)
        NotificationCenter.default.post(name: .cloudflareAccountChanged, object: nil, userInfo: ["accountId": account.id])
    }

    /// Reads the account list and returns the selected account. Falls back to the account of the
    /// first zone when the key cannot list accounts.
    static func resolveAccount(using service: any ZoneServiceProtocol = ZoneService.shared) async -> Account? {
        let login = currentLogin()
        let storedId = storedAccountId()
        if let accounts = try? await service.getAccounts(), currentLogin() == login,
           let chosen = resolve(accounts, storedId: storedId) {
            return chosen
        }
        guard currentLogin() == login else { return nil }
        // A stored choice is authoritative: falling back to the first zone's
        // account after a transient failure would silently target writes at
        // the wrong Cloudflare account.
        if let storedId {
            return Account(id: storedId, name: String(localized: "Cloudflare Account"))
        }
        if let zones = try? await service.getZones().0, currentLogin() == login,
           let zoneAccount = zones.first?.account {
            return Account(id: zoneAccount.id, name: zoneAccount.name ?? String(localized: "Cloudflare Account"))
        }
        return nil
    }

    /// Account filter for zone lists (see `filterAccountId`). `nil` when the account list cannot be read.
    static func resolveZoneFilterAccountId(using service: any ZoneServiceProtocol = ZoneService.shared) async -> String? {
        let login = currentLogin()
        let storedId = storedAccountId()
        guard let accounts = try? await service.getAccounts(), currentLogin() == login else { return nil }
        return filterAccountId(for: accounts, storedId: storedId)
    }

    /// The selected account ID, or an empty string when none can be determined.
    static func resolveAccountId(using service: any ZoneServiceProtocol = ZoneService.shared) async -> String {
        await resolveAccount(using: service)?.id ?? ""
    }
}
