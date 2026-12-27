import Foundation

// MARK: - Presentation

/// Values the dashboard cards display. A value is `nil` until its request succeeded (or came from
/// the cached snapshot); the views show "—" for it, never a made-up 0.
extension DashboardViewModel {
    /// Headline number of an overview tile.
    func loadedValue(_ card: DashboardCard) -> String? {
        guard loadedCards.contains(card) else { return nil }
        switch card {
        case .zones: return "\(activeZonesCount) / \(zones.count)"
        case .compute: return "\(workers.count + pages.count)"
        case .storage: return "\(totalStorageCount)"
        case .tunnels: return "\(tunnels.count)"
        }
    }

    /// The selected Cloudflare account's ID, `nil` while unknown.
    var accountId: String? {
        guard let id = selectedAccount?.id, !id.isEmpty else { return nil }
        return id
    }

    /// True once every source behind "Needs Attention" (zones, Pages deployments, Cloudflare
    /// incidents, certificate packs) finished a check for the current account, so an empty list
    /// may be shown as "All Good" instead of looking fine while still loading. A cached snapshot
    /// alone does not count: it cannot prove the incidents or certificates are fine.
    var attentionChecked: Bool {
        loadedCards.contains(.zones) && cardErrors[.zones] == nil
            && pagesCheckFinished && incidentsCheckFinished && certificatesCheckFinished
    }

    /// At least one attention source failed, so an empty list is "unknown", not "All Good".
    var attentionCheckFailed: Bool {
        pagesCheckFailed || incidentsCheckFailed || certificatesCheckFailed
            || (loadedCards.contains(.zones) && cardErrors[.zones] != nil)
    }
}
