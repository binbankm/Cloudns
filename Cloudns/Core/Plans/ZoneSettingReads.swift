import Combine
import Foundation

// MARK: - Zone setting read status

/// Remembers which zone settings could not be read, so their rows show "couldn't load" and stay disabled
/// instead of presenting a default value as if it were the real one (and letting the user write over it).
@MainActor
final class ZoneSettingReadStatus: ObservableObject {
    static let shared = ZoneSettingReadStatus()

    @Published private(set) var failures: [String: Set<String>] = [:]

    private var accountObserver: NSObjectProtocol?

    init() {
        // Read failures are per login (permissions differ); a previous
        // account's failures must not disable rows for the next account.
        accountObserver = NotificationCenter.default.addObserver(
            forName: .accountSwitched, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reset() }
        }
    }

    func record(zoneId: String, settingId: String, succeeded: Bool) {
        var set = failures[zoneId] ?? []
        if succeeded {
            guard set.contains(settingId) else { return }
            set.remove(settingId)
        } else {
            guard !set.contains(settingId) else { return }
            set.insert(settingId)
        }
        failures[zoneId] = set
    }

    func didFail(_ settingId: String, zoneId: String) -> Bool {
        failures[zoneId]?.contains(settingId) ?? false
    }

    func reset() {
        failures = [:]
    }
}

// MARK: - Reader

/// Reads one zone setting (`GET zones/{id}/settings/{setting}`) and records the outcome.
enum ZoneSettingReader {
    /// The setting, or nil when it could not be read (request failed or returned no result).
    static func read(zoneId: String, _ settingId: String, path: String? = nil) async -> ZoneSetting? {
        let setting: ZoneSetting?
        do {
            let request = try AuthenticatedRequestFactory.shared.createAuthenticatedRequest(
                path: path ?? "zones/\(zoneId)/settings/\(settingId)"
            )
            let (result, _): (ZoneSetting?, ResultInfo?) = try await HTTPNetworkClient.shared.performRequest(request)
            setting = result
        } catch {
            setting = nil
        }
        await ZoneSettingReadStatus.shared.record(zoneId: zoneId, settingId: settingId, succeeded: setting != nil)
        if let editable = setting?.editable {
            await ZonePlanStore.shared.recordEditable(settingId, zoneId: zoneId, editable: editable)
        }
        return setting
    }

    /// Throws when every read in a group failed, so the page shows one error instead of a screen of defaults.
    static func requireAny(_ settings: [ZoneSetting?]) throws {
        guard !settings.isEmpty, settings.allSatisfy({ $0 == nil }) else { return }
        throw APIError.cloudflareError(String(localized: "Couldn't load these settings. Check your connection and permissions, then try again."))
    }
}
