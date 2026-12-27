import Foundation

// MARK: - Widget sync

/// Hands the dashboard's data to the widgets (App Group snapshots only; widgets never fetch).
extension DashboardViewModel {
    func syncTopZoneToWidget() {
        guard let topZone = recentZones.first ?? zones.first else { return }
        WidgetDataStore.shared.syncZoneWithAnalytics(zone: topZone)
    }

    func syncTopWorkerToWidget() {
        guard let accountId = selectedAccount?.id, let topWorker = workers.first else { return }
        WidgetDataStore.shared.syncWorkerWithAnalytics(script: topWorker, accountId: accountId)
    }

    func syncTopPagesToWidget() {
        guard let accountId = selectedAccount?.id, let topPage = pages.first else { return }
        WidgetDataStore.shared.syncPagesWithAnalytics(project: topPage, accountId: accountId)
    }
}
