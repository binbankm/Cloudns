import BackgroundTasks
import Foundation
import WidgetKit

// MARK: - Widget background refresh

/// Keeps the widget snapshots current while Cloudns is closed.
///
/// The widget itself never signs in or goes online; only the app does. iOS wakes the app for a
/// `BGAppRefreshTask` when it decides to (battery, usage, Low Power Mode and Background App Refresh
/// all play a part), so `earliestInterval` is the soonest a refresh may run, not a promise of when it
/// will. Opening the app refreshes as well, at most every `foregroundThrottle`.
///
/// The identifier is a plain string listed in Info.plist (`BGTaskSchedulerPermittedIdentifiers`), not
/// derived from the bundle id, so it keeps working after a signing tool renames the bundle id. The
/// `fetch` background mode is an Info.plist key, not an entitlement, so free Apple ID, personal and
/// enterprise signing all keep it.
enum WidgetBackgroundRefresh {
    /// Must match the entry in `BGTaskSchedulerPermittedIdentifiers` (checked by `WidgetRefreshTests`).
    nonisolated static let taskIdentifier = "cloudns.widget-refresh"

    /// Soonest next background run that is requested; iOS often waits longer.
    nonisolated static let earliestInterval: TimeInterval = 30 * 60

    /// Asks iOS for the next background run. Submitting again replaces the pending request.
    nonisolated static func schedule(now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = now.addingTimeInterval(earliestInterval)
        // Fails in the simulator and when Background App Refresh is off; the foreground refresh still runs.
        try? BGTaskScheduler.shared.submit(request)
    }
}

// MARK: - Refresher

/// Fetches fresh numbers for what the widgets show and saves them as snapshots.
@MainActor
enum WidgetSnapshotRefresher {
    /// Opening the app more often than this reuses the snapshots saved last time.
    static let foregroundThrottle: TimeInterval = 5 * 60

    private static var lastRun: Date?

    /// Whether a refresh would run now: signed in, a shared container exists, and (unless `force`)
    /// the last refresh is older than `foregroundThrottle`.
    static func shouldRun(force: Bool, isSignedIn: Bool, isSharingAvailable: Bool, lastRun: Date?, now: Date) -> Bool {
        guard isSignedIn, isSharingAvailable else { return false }
        guard !force, let lastRun else { return true }
        return now.timeIntervalSince(lastRun) >= foregroundThrottle
    }

    /// Refreshes the zone, Worker, Pages and status snapshots the widgets show. `force` skips the throttle
    /// (background runs are already rationed by iOS).
    static func refresh(force: Bool) async {
        let store = WidgetDataStore.shared
        let isSignedIn = UserDefaults.standard.bool(forKey: AppStorageKey.isLoggedIn)
        guard shouldRun(force: force, isSignedIn: isSignedIn, isSharingAvailable: store.isSharedContainerAvailable,
                        lastRun: lastRun, now: Date()) else { return }
        lastRun = Date()
        async let zone: Void = refreshZone(store: store)
        async let developer: Void = refreshDeveloper(store: store)
        async let status: Void = refreshStatus(store: store)
        _ = await (zone, developer, status)
    }

    /// The zone the static widget follows; its details are fetched again so a paused or renamed zone shows
    /// up. When a domain-picker widget is placed, the picker's choices are refreshed too, one at a time,
    /// without changing the domain the static widget follows.
    private static func refreshZone(store: WidgetDataStore) async {
        let currentId = store.loadZoneSnapshot()?.id
        if let currentId, WidgetIdentifier.isUsable(currentId), let zone = try? await ZoneService.shared.getZoneDetails(zoneId: currentId) {
            await store.refreshZoneSnapshot(zone: zone)
        }
        guard await PlacedWidgets.contains(kind: PlacedWidgets.zonePickerKind) else { return }
        for id in store.zoneChoiceIds where id != currentId {
            guard let zone = try? await ZoneService.shared.getZoneDetails(zoneId: id) else { continue }
            await store.refreshZoneSnapshot(zone: zone, makeCurrent: false)
        }
    }

    /// The Worker and Pages project the widgets show, in the account chosen in the app.
    private static func refreshDeveloper(store: WidgetDataStore) async {
        guard let accountId = CloudflareAccountSelection.storedAccountId() else { return }
        if let worker = store.loadWorkerSnapshot(), WidgetIdentifier.isUsable(worker.id) {
            await store.refreshWorkerSnapshot(scriptName: worker.id, accountId: accountId)
        }
        if let pages = store.loadPagesSnapshot(), WidgetIdentifier.isUsable(pages.id),
           let project = try? await PagesService.shared.getPagesProjects(accountId: accountId).first(where: { $0.id == pages.id }) {
            await store.refreshPagesSnapshot(project: project, accountId: accountId)
        }
    }

    private static func refreshStatus(store: WidgetDataStore) async {
        guard let summary = try? await CloudflareStatusService.shared.fetchCloudflareStatus(),
              let snapshot = WidgetSnapshotBuilder.status(summary) else { return }
        store.saveStatusSnapshot(snapshot)
    }
}

// MARK: - Placed widgets

/// Which widget kinds are on the Home Screen or Lock Screen, so work is only done for widgets in use.
enum PlacedWidgets {
    /// Kind of the iOS 17.2+ domain-picker widget (`ZonePickerWidget` in the extension).
    static let zonePickerKind = "ZoneOverviewPickerWidget"

    static func contains(kind: String) async -> Bool {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                let kinds = (try? result.get())?.map(\.kind) ?? []
                continuation.resume(returning: kinds.contains(kind))
            }
        }
    }
}
