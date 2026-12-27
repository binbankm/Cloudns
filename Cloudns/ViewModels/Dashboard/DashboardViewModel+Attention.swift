import Foundation

// MARK: - Needs Attention

extension DashboardViewModel {
    /// Items for the "Needs Attention" card.
    var attentionItems: [DashboardAttentionItem] {
        DashboardAttention.items(
            zones: zones,
            incidents: cloudflareIncidents,
            pagesProjects: pages,
            certificateAlerts: certificateAlerts
        )
    }

    /// Hands the "Needs Attention" list to the widget, only after the zones loaded: a failed load must
    /// not look like "nothing needs attention".
    func shareAttentionWithWidget() {
        guard loadedCards.contains(.zones), cardErrors[.zones] == nil else { return }
        WidgetDataStore.shared.saveAttentionSnapshot(WidgetSnapshotBuilder.attention(attentionItems))
    }
}
