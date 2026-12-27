import Foundation
import Security

protocol KeychainHelperProtocol: Sendable {
    @discardableResult
    func save(_ data: Data, service: String, account: String) -> OSStatus
    func read(service: String, account: String) -> Data?
    /// Account names only (never the secret values), plus the raw status so callers can
    /// tell "no accounts" (`errSecItemNotFound`) from "keychain locked / unavailable".
    func readAccounts(service: String) -> (accounts: [String], status: OSStatus)
    @discardableResult
    func delete(service: String, account: String) -> OSStatus
    @discardableResult
    func deleteAll(service: String) -> OSStatus
    @discardableResult
    func saveString(_ string: String, service: String, account: String) -> OSStatus
    func readString(service: String, account: String) -> String?
}

final class KeychainHelper: KeychainHelperProtocol, Sendable {
    static let standard = KeychainHelper()

    init() {}

    @discardableResult
    func save(_ data: Data, service: String, account: String) -> OSStatus {
        let query = [
            kSecValueData: data,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ] as CFDictionary

        // Add data to keychain
        let status = SecItemAdd(query, nil)

        // Item already exists, thus update it
        if status == errSecDuplicateItem {
            let updateQuery = [
                kSecAttrService: service,
                kSecAttrAccount: account,
                kSecClass: kSecClassGenericPassword
            ] as CFDictionary

            let attributesToUpdate = [
                kSecValueData: data,
                kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ] as CFDictionary

            let updateStatus = SecItemUpdate(updateQuery, attributesToUpdate)
            // Deleted between the add and the update: retry the add once.
            if updateStatus == errSecItemNotFound {
                return SecItemAdd(query, nil)
            }
            return updateStatus
        }
        return status
    }

    func read(service: String, account: String) -> Data? {
        let query = [
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecClass: kSecClassGenericPassword,
            kSecReturnData: true
        ] as CFDictionary

        var result: AnyObject?
        SecItemCopyMatching(query, &result)

        return (result as? Data)
    }

    func readAccounts(service: String) -> (accounts: [String], status: OSStatus) {
        let query = [
            kSecAttrService: service,
            kSecClass: kSecClassGenericPassword,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll
        ] as CFDictionary

        var result: AnyObject?
        let status = SecItemCopyMatching(query, &result)
        guard status == errSecSuccess, let items = result as? [[String: Any]] else {
            return ([], status)
        }
        let accounts = items.compactMap { $0[kSecAttrAccount as String] as? String }
        return (accounts, status)
    }

    @discardableResult
    func delete(service: String, account: String) -> OSStatus {
        let query = [
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecClass: kSecClassGenericPassword
        ] as CFDictionary

        return SecItemDelete(query)
    }

    @discardableResult
    func deleteAll(service: String) -> OSStatus {
        let query = [
            kSecAttrService: service,
            kSecClass: kSecClassGenericPassword
        ] as CFDictionary

        return SecItemDelete(query)
    }

    // Convenience for Strings
    @discardableResult
    func saveString(_ string: String, service: String, account: String) -> OSStatus {
        let data = Data(string.utf8)
        return save(data, service: service, account: account)
    }

    func readString(service: String, account: String) -> String? {
        guard let data = read(service: service, account: account) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
