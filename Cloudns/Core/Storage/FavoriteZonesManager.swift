import Foundation

// MARK: - FavoriteZonesManager

/// Domains the user starred, per login (like `RecentZonesManager`). Favourites come first in the
/// zone widget's picker, ahead of recently opened domains.
@MainActor
public final class FavoriteZonesManager {
    public static let shared = FavoriteZonesManager()

    /// More than the widget offers is fine; the widget takes the first `WidgetZoneChoices.limit`.
    private let maxCount = 50

    private init() {}

    private var storageKey: String {
        let email = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "default"
        return "favoriteZoneIds_\(email)"
    }

    /// Starred zone ids, most recently starred first.
    public private(set) var favoriteZoneIds: [String] {
        get { UserDefaults.standard.stringArray(forKey: storageKey) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: storageKey) }
    }

    public func isFavorite(zoneId: String) -> Bool {
        favoriteZoneIds.contains(zoneId)
    }

    /// Stars or unstars a zone and tells the widget which domains its picker offers now.
    public func toggle(zoneId: String) {
        guard !zoneId.isEmpty else { return }
        favoriteZoneIds = Self.toggled(favoriteZoneIds, zoneId: zoneId, limit: maxCount)
        WidgetZoneChoiceSync.publish()
    }

    /// Every login's favourites (logout / reinstall wipe), not just the active one.
    public func clearAllAccounts() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys
            where key.hasPrefix("favoriteZoneIds_") {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    nonisolated static func toggled(_ ids: [String], zoneId: String, limit: Int) -> [String] {
        if ids.contains(zoneId) {
            return ids.filter { $0 != zoneId }
        }
        return Array(([zoneId] + ids).prefix(limit))
    }
}

// MARK: - Widget choices

/// Tells the widget which domains its picker offers: favourites first, then recently opened.
@MainActor
enum WidgetZoneChoiceSync {
    static func publish() {
        let ids = WidgetZoneChoices.ids(
            favorites: FavoriteZonesManager.shared.favoriteZoneIds,
            recents: RecentZonesManager.shared.recentZoneIds
        )
        WidgetDataStore.shared.saveZoneChoiceIds(ids)
    }
}
