import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

// MARK: - WidgetDataStore

@MainActor
public final class WidgetDataStore {
    public static let shared = WidgetDataStore()

    /// The shared group this build can really open (see `SharedAppGroup`); the project's own id when none.
    public static var appGroupIdentifier: String {
        SharedAppGroup.currentIdentifier ?? SharedAppGroup.defaultIdentifier
    }

    /// `false` when the app was signed without a usable App Group: the widget then can't see anything
    /// the app saves, and Settings says so instead of leaving the widget silently empty.
    public let isSharedContainerAvailable: Bool

    /// The group id in use, for the diagnostics row in Settings.
    public let sharedGroupIdentifier: String?

    private let userDefaults: UserDefaults

    private enum Keys {
        static let activeAccount = "cloudns.widget.active.account"
        static let zoneSnapshot = "cloudns.widget.zone.snapshot"
        static let workerSnapshot = "cloudns.widget.worker.snapshot"
        static let pagesSnapshot = "cloudns.widget.pages.snapshot"
        static let statusSnapshot = "cloudns.widget.status.snapshot"
        static let allZonesList = "cloudns.widget.zones.all"
        static let zoneSnapshotsById = "cloudns.widget.zone.snapshots"
        static let zoneChoices = "cloudns.widget.zone.choices"
        static let widgetHeartbeat = "cloudns.widget.heartbeat"
    }

    /// The account whose data is shared; the widget reads the same value from `Keys.activeAccount`.
    private var activeAccountScope: String {
        Self.scope(stored: userDefaults.string(forKey: Keys.activeAccount),
                   signedIn: UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail))
    }

    /// The shared value wins (sign-in and account switches write it); the signed-in email otherwise.
    nonisolated static func scope(stored: String?, signedIn: String?) -> String {
        if let stored, !stored.isEmpty { return stored }
        if let signedIn, !signedIn.isEmpty { return signedIn }
        return "default"
    }

    /// Writes the shared value when it is missing.
    ///
    /// It used to be written only on sign-in or account switch. An account signed in before the build had
    /// an App Group never wrote it, so the app saved domains under its email while the widget, finding no
    /// shared value, read the "default" scope and offered no domains (device report 2026-12-25 19:35).
    private func shareActiveAccountScope() {
        let stored = userDefaults.string(forKey: Keys.activeAccount) ?? ""
        let signedIn = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
        if stored.isEmpty, !signedIn.isEmpty {
            userDefaults.set(signedIn, forKey: Keys.activeAccount)
        }
    }

    private func scopedKey(_ base: String) -> String {
        "\(base)_\(activeAccountScope)"
    }

    private func scopedFileName(_ base: String) -> String {
        let cleanScope = activeAccountScope.replacingOccurrences(of: "@", with: "_").replacingOccurrences(of: ".", with: "_")
        return "\(base)_\(cleanScope).json"
    }

    private var containerFolderURL: URL? {
        guard let group = sharedGroupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private init() {
        let group = SharedAppGroup.currentIdentifier
        self.sharedGroupIdentifier = group
        if let group, let sharedDefaults = UserDefaults(suiteName: group) {
            self.userDefaults = sharedDefaults
            self.isSharedContainerAvailable = true
        } else {
            self.userDefaults = .standard
            self.isSharedContainerAvailable = false
        }
        if isSharedContainerAvailable {
            shareActiveAccountScope()
        }
    }

    /// When a widget last asked for data (the widget writes this on every refresh); `nil` if never.
    public var widgetLastRun: Date? {
        guard isSharedContainerAvailable else { return nil }
        return userDefaults.object(forKey: Keys.widgetHeartbeat) as? Date
    }

    public func syncActiveAccount(_ email: String) {
        userDefaults.set(email, forKey: Keys.activeAccount)
        notifyWidgetsToReload()
    }

    // MARK: - Zone Snapshot Operations

    /// Saves a zone's snapshot. `makeCurrent` also makes it the domain the static widget follows; refreshing
    /// a picker choice in the background passes `false` so it never changes that domain.
    public func saveZoneSnapshot(_ snapshot: ZoneWidgetSnapshot, makeCurrent: Bool = true) {
        guard WidgetIdentifier.isUsable(snapshot.id), let data = try? JSONEncoder().encode(snapshot) else { return }
        shareActiveAccountScope()
        storeSnapshotById(snapshot)
        guard makeCurrent else {
            notifyWidgetsToReload()
            return
        }
        userDefaults.set(data, forKey: scopedKey(Keys.zoneSnapshot))
        userDefaults.set(data, forKey: Keys.zoneSnapshot) // Fallback for backward compat
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("zone_snapshot")) {
            try? data.write(to: fileURL, options: .atomic)
        }
        notifyWidgetsToReload()
    }

    /// Shares the account's zone names and ids with the widget.
    public func saveZoneDirectory(_ zones: [Zone]) {
        let entries = zones.filter { WidgetIdentifier.isUsable($0.id) }.map { ZoneWidgetDirectoryEntry(id: $0.id, name: $0.name) }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        shareActiveAccountScope()
        userDefaults.set(data, forKey: scopedKey(Keys.allZonesList))
        // Unscoped copy of the latest list, a fallback for the widget if the scopes ever disagree.
        userDefaults.set(data, forKey: Keys.allZonesList)
        // Reload so a widget showing "Open Cloudns first" updates.
        notifyWidgetsToReload()
    }

    /// The saved snapshot, or `nil` when none was saved for the signed-in account.
    public func loadZoneSnapshot() -> ZoneWidgetSnapshot? {
        if let data = userDefaults.data(forKey: scopedKey(Keys.zoneSnapshot)),
           let snapshot = try? JSONDecoder().decode(ZoneWidgetSnapshot.self, from: data) {
            return snapshot
        }
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("zone_snapshot")),
           let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(ZoneWidgetSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    // MARK: - Pre-fetch & Sync Zone Snapshot with Analytics

    /// Starts `refreshZoneSnapshot(zone:)` without waiting (for views and view models).
    public func syncZoneWithAnalytics(zone: Zone) {
        Task { await refreshZoneSnapshot(zone: zone) }
    }

    /// Saves what is already known right away, then the cached and the live analytics as they arrive.
    /// Returns once the live request has finished, so a background refresh can wait for it.
    /// `makeCurrent: false` refreshes a picker choice without changing the domain the static widget follows.
    public func refreshZoneSnapshot(zone: Zone, makeCurrent: Bool = true) async {
        let previous = storedSnapshot(zoneId: zone.id) ?? loadZoneSnapshot()
        saveZoneSnapshot(WidgetSnapshotBuilder.zone(zone, totals: nil, previous: previous), makeCurrent: makeCurrent)

        let cacheKey = SWRCacheStore.accountScopedKey("zone_analytics_\(zone.id)_1")
        if let cached = await SWRCacheStore.shared.get(forKey: cacheKey, as: ZoneAnalyticsSnapshot.self) {
            let snapshot = WidgetSnapshotBuilder.zone(zone, totals: WidgetSnapshotBuilder.ZoneTotals(cached.dataPoints), previous: previous)
            saveZoneSnapshot(snapshot, makeCurrent: makeCurrent)
        }
        if let analytics = try? await AnalyticsService.shared.getDashboardAnalytics(zoneTag: zone.id, days: 1),
           let groups = analytics.viewer.zones?.first?.httpRequests1hGroups {
            saveZoneSnapshot(WidgetSnapshotBuilder.zone(zone, totals: WidgetSnapshotBuilder.ZoneTotals(groups), previous: previous), makeCurrent: makeCurrent)
        }
    }

    /// New 24-hour analytics for a zone that already has a snapshot (from the zone's analytics page).
    /// A zone without one is skipped: its name and status are not known here.
    func updateZoneTraffic(zoneId: String, totals: WidgetSnapshotBuilder.ZoneTotals) {
        guard let base = storedSnapshot(zoneId: zoneId) ?? loadZoneSnapshot().flatMap({ $0.id == zoneId ? $0 : nil }) else { return }
        saveZoneSnapshot(WidgetSnapshotBuilder.zone(base, totals: totals))
    }

    // MARK: - Worker Snapshot Operations

    public func saveWorkerSnapshot(_ snapshot: WorkerWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        userDefaults.set(data, forKey: scopedKey(Keys.workerSnapshot))
        userDefaults.set(data, forKey: Keys.workerSnapshot)
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("worker_snapshot")) {
            try? data.write(to: fileURL, options: .atomic)
        }
        notifyWidgetsToReload()
    }

    /// The saved snapshot, or `nil` when none was saved for the signed-in account.
    public func loadWorkerSnapshot() -> WorkerWidgetSnapshot? {
        if let data = userDefaults.data(forKey: scopedKey(Keys.workerSnapshot)),
           let snapshot = try? JSONDecoder().decode(WorkerWidgetSnapshot.self, from: data) {
            return snapshot
        }
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("worker_snapshot")),
           let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(WorkerWidgetSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    /// Starts `refreshWorkerSnapshot(scriptName:accountId:)` without waiting (for views and view models).
    public func syncWorkerWithAnalytics(script: WorkerScript, accountId: String) {
        Task { await refreshWorkerSnapshot(scriptName: script.id, accountId: accountId) }
    }

    /// Saves what is already known right away, then the live analytics when they arrive.
    /// Returns once the live request has finished, so a background refresh can wait for it.
    public func refreshWorkerSnapshot(scriptName: String, accountId: String) async {
        let previous = loadWorkerSnapshot()
        saveWorkerSnapshot(WidgetSnapshotBuilder.worker(scriptName: scriptName, items: nil, previous: previous))
        if let items = try? await AnalyticsService.shared.getWorkerAnalytics(accountId: accountId, scriptName: scriptName, days: 1) {
            saveWorkerSnapshot(WidgetSnapshotBuilder.worker(scriptName: scriptName, items: items, previous: previous))
        }
    }

    // MARK: - Pages Snapshot Operations

    public func savePagesSnapshot(_ snapshot: PagesWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        userDefaults.set(data, forKey: scopedKey(Keys.pagesSnapshot))
        userDefaults.set(data, forKey: Keys.pagesSnapshot)
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("pages_snapshot")) {
            try? data.write(to: fileURL, options: .atomic)
        }
        notifyWidgetsToReload()
    }

    /// The saved snapshot, or `nil` when none was saved for the signed-in account.
    public func loadPagesSnapshot() -> PagesWidgetSnapshot? {
        if let data = userDefaults.data(forKey: scopedKey(Keys.pagesSnapshot)),
           let snapshot = try? JSONDecoder().decode(PagesWidgetSnapshot.self, from: data) {
            return snapshot
        }
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("pages_snapshot")),
           let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(PagesWidgetSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    /// Starts `refreshPagesSnapshot(project:accountId:)` without waiting (for views and view models).
    public func syncPagesWithAnalytics(project: PagesProject, accountId: String) {
        Task { await refreshPagesSnapshot(project: project, accountId: accountId) }
    }

    /// Saves what is already known right away, then the live analytics when they arrive.
    /// Returns once the live request has finished, so a background refresh can wait for it.
    public func refreshPagesSnapshot(project: PagesProject, accountId: String) async {
        let previous = loadPagesSnapshot()
        savePagesSnapshot(WidgetSnapshotBuilder.pages(project, items: nil, previous: previous))
        if let items = try? await AnalyticsService.shared.getPagesAnalytics(accountId: accountId, projectName: project.name, days: 1) {
            savePagesSnapshot(WidgetSnapshotBuilder.pages(project, items: items, previous: previous))
        }
    }

    // MARK: - CF Status Snapshot Operations

    public func saveStatusSnapshot(_ snapshot: CFStatusWidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        userDefaults.set(data, forKey: scopedKey(Keys.statusSnapshot))
        userDefaults.set(data, forKey: Keys.statusSnapshot)
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("status_snapshot")) {
            try? data.write(to: fileURL, options: .atomic)
        }
        notifyWidgetsToReload()
    }

    /// The saved snapshot, or `nil` when none was saved for the signed-in account.
    public func loadStatusSnapshot() -> CFStatusWidgetSnapshot? {
        if let data = userDefaults.data(forKey: scopedKey(Keys.statusSnapshot)),
           let snapshot = try? JSONDecoder().decode(CFStatusWidgetSnapshot.self, from: data) {
            return snapshot
        }
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName("status_snapshot")),
           let data = try? Data(contentsOf: fileURL),
           let snapshot = try? JSONDecoder().decode(CFStatusWidgetSnapshot.self, from: data) {
            return snapshot
        }
        return nil
    }

    // MARK: - Needs Attention

    /// Shares the dashboard's "Needs Attention" list with the attention widget.
    public func saveAttentionSnapshot(_ snapshot: AttentionWidgetSnapshot) {
        guard isSharedContainerAvailable, let data = try? JSONEncoder().encode(snapshot) else { return }
        shareActiveAccountScope()
        userDefaults.set(data, forKey: scopedKey(AttentionWidgetSnapshot.storageKey))
        notifyWidgetsToReload()
    }

    /// The list saved for the signed-in account, or `nil` when the dashboard has not loaded yet.
    public func loadAttentionSnapshot() -> AttentionWidgetSnapshot? {
        guard let data = userDefaults.data(forKey: scopedKey(AttentionWidgetSnapshot.storageKey)) else { return nil }
        return try? JSONDecoder().decode(AttentionWidgetSnapshot.self, from: data)
    }

    // MARK: - Theme

    /// Shares the accent colour with the widgets; reloads them only when it changed.
    public func saveTheme(_ theme: WidgetThemeSnapshot) {
        guard isSharedContainerAvailable, let data = try? JSONEncoder().encode(theme),
              userDefaults.data(forKey: WidgetThemeSnapshot.storageKey) != data else { return }
        userDefaults.set(data, forKey: WidgetThemeSnapshot.storageKey)
        notifyWidgetsToReload()
    }

    // MARK: - Reload Trigger

    private var widgetReloadTask: Task<Void, Never>?

    public func notifyWidgetsToReload() {
        #if canImport(WidgetKit)
        widgetReloadTask?.cancel()
        widgetReloadTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            // Every widget reads from this store (and the theme), so all of them reload together.
            WidgetCenter.shared.reloadAllTimelines()
        }
        #endif
    }
}

// MARK: - Diagnostics and clean-up

extension WidgetDataStore {
    /// What the widget last recorded in this container; `nil` if it never wrote here.
    var widgetDiagnostics: WidgetDiagnostics? {
        guard isSharedContainerAvailable, let data = userDefaults.data(forKey: WidgetDiagnostics.storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetDiagnostics.self, from: data)
    }

    /// Domains currently shared with the widget for the signed-in account.
    public var sharedZoneCount: Int {
        guard let data = userDefaults.data(forKey: scopedKey(Keys.allZonesList)),
              let list = try? JSONDecoder().decode([ZoneWidgetDirectoryEntry].self, from: data) else { return 0 }
        return list.count
    }

    /// Drops the zone, Worker and Pages snapshots after the user switches to another Cloudflare
    /// account under the same login, so widgets never keep showing the previous account's data.
    /// The next dashboard or zone list load writes the new account's snapshots.
    public func clearCloudflareAccountSnapshots() {
        let bases = [(Keys.zoneSnapshot, "zone_snapshot"), (Keys.workerSnapshot, "worker_snapshot"), (Keys.pagesSnapshot, "pages_snapshot")]
        for (key, file) in bases {
            userDefaults.removeObject(forKey: scopedKey(key))
            userDefaults.removeObject(forKey: key)
            if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName(file)) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        userDefaults.removeObject(forKey: scopedKey(Keys.zoneSnapshotsById))
        userDefaults.removeObject(forKey: scopedKey(Keys.zoneChoices))
        userDefaults.removeObject(forKey: scopedKey(Keys.allZonesList))
        userDefaults.removeObject(forKey: Keys.allZonesList)
        notifyWidgetsToReload()
    }

    public func clearAll() {
        userDefaults.removeObject(forKey: Keys.activeAccount)
        userDefaults.removeObject(forKey: Keys.zoneSnapshot)
        userDefaults.removeObject(forKey: Keys.workerSnapshot)
        userDefaults.removeObject(forKey: Keys.pagesSnapshot)
        userDefaults.removeObject(forKey: Keys.statusSnapshot)
        userDefaults.removeObject(forKey: Keys.allZonesList)
        // Account-scoped copies (snapshots per account, per-zone snapshots, zone directory).
        for key in userDefaults.dictionaryRepresentation().keys where key.hasPrefix("cloudns.widget.") {
            userDefaults.removeObject(forKey: key)
        }

        if let container = containerFolderURL {
            let fm = FileManager.default
            if let contents = try? fm.contentsOfDirectory(at: container, includingPropertiesForKeys: nil) {
                for fileURL in contents where fileURL.pathExtension == "json" {
                    try? fm.removeItem(at: fileURL)
                }
            }
        }

        notifyWidgetsToReload()
    }
}

// MARK: - Per-zone snapshots and picker choices

extension WidgetDataStore {
    /// Most zones a widget can be pinned to keep their own snapshot; capped to bound storage.
    private static let zoneSnapshotLimit = 50

    /// Keeps one snapshot per zone so a widget configured for a specific domain can show it.
    private func storeSnapshotById(_ snapshot: ZoneWidgetSnapshot) {
        let key = scopedKey(Keys.zoneSnapshotsById)
        var all = (userDefaults.data(forKey: key))
            .flatMap { try? JSONDecoder().decode([String: ZoneWidgetSnapshot].self, from: $0) } ?? [:]
        all[snapshot.id] = snapshot
        if all.count > Self.zoneSnapshotLimit {
            let keep = all.values.sorted { $0.lastUpdated > $1.lastUpdated }.prefix(Self.zoneSnapshotLimit)
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.id, $0) })
        }
        if let data = try? JSONEncoder().encode(all) {
            userDefaults.set(data, forKey: key)
        }
    }

    private func storedSnapshot(zoneId: String) -> ZoneWidgetSnapshot? {
        guard let data = userDefaults.data(forKey: scopedKey(Keys.zoneSnapshotsById)),
              let all = try? JSONDecoder().decode([String: ZoneWidgetSnapshot].self, from: data) else { return nil }
        return all[zoneId]
    }

    /// Domains the widget's picker offers (see `WidgetZoneChoices`), in order.
    public func saveZoneChoiceIds(_ ids: [String]) {
        guard isSharedContainerAvailable else { return }
        shareActiveAccountScope()
        userDefaults.set(WidgetZoneChoices.ids(favorites: [], recents: ids), forKey: scopedKey(Keys.zoneChoices))
        notifyWidgetsToReload()
    }

    /// The ids last passed to `saveZoneChoiceIds`.
    public var zoneChoiceIds: [String] {
        userDefaults.stringArray(forKey: scopedKey(Keys.zoneChoices)) ?? []
    }
}
