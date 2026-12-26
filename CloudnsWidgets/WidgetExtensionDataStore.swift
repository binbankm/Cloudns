import Foundation

// MARK: - WidgetDataStore

/// Read-only view of what the app saved in the shared App Group.
///
/// The widget never signs in, never reads the Keychain and never touches the network: everything it
/// shows comes from here. When there is no usable group, or the app has saved nothing yet, the
/// readers return `nil` and the widget explains why (see `WidgetNotice`) instead of showing samples.
public final class WidgetDataStore: @unchecked Sendable {
    public static let shared = WidgetDataStore()

    /// `false` when this build has no usable App Group, so nothing the app saved is visible here.
    public let isSharedContainerAvailable: Bool

    private let sharedGroupIdentifier: String?

    private let userDefaults: UserDefaults

    /// Storage names shared with the app's `WidgetDataStore`; changing one breaks existing widgets.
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

    private var activeAccountScope: String {
        let stored = userDefaults.string(forKey: Keys.activeAccount) ?? "default"
        return stored.isEmpty ? "default" : stored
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
    }

    /// Lets the app's diagnostics show when a widget last ran (tells "widget never runs" apart from "no data").
    public func recordWidgetRun(at date: Date = Date()) {
        record(.timeline, at: date)
    }

    /// Notes in the shared container which request ran, which group the widget opened, how many
    /// domains it found and, for the zone widget, what it ended up showing. The app shows this in
    /// Feedback & Diagnostics; if it never appears there, the app and the widget use different containers.
    func record(_ event: WidgetDiagnostics.Event, outcome: WidgetDiagnostics.Outcome? = nil, at date: Date = Date()) {
        guard isSharedContainerAvailable else { return }
        if event == .timeline {
            userDefaults.set(date, forKey: Keys.widgetHeartbeat)
        }
        let previous = userDefaults.data(forKey: WidgetDiagnostics.storageKey)
            .flatMap { try? JSONDecoder().decode(WidgetDiagnostics.self, from: $0) } ?? WidgetDiagnostics()
        let next = previous.recording(event, group: sharedGroupIdentifier, zoneCount: loadZoneDirectory().count, outcome: outcome, at: date)
        if let data = try? JSONEncoder().encode(next) {
            userDefaults.set(data, forKey: WidgetDiagnostics.storageKey)
        }
    }

    // MARK: - Snapshots

    /// The zone the app synced last, or `nil` when it has saved none.
    public func zoneSnapshot() -> ZoneWidgetSnapshot? {
        load(ZoneWidgetSnapshot.self, key: Keys.zoneSnapshot, file: "zone_snapshot").flatMap { WidgetIdentifier.isUsable($0.id) ? $0 : nil }
    }

    /// The Worker the app synced last, or `nil` when it has saved none.
    public func workerSnapshot() -> WorkerWidgetSnapshot? {
        load(WorkerWidgetSnapshot.self, key: Keys.workerSnapshot, file: "worker_snapshot").flatMap { WidgetIdentifier.isUsable($0.id) ? $0 : nil }
    }

    /// The Pages project the app synced last, or `nil` when it has saved none.
    public func pagesSnapshot() -> PagesWidgetSnapshot? {
        load(PagesWidgetSnapshot.self, key: Keys.pagesSnapshot, file: "pages_snapshot").flatMap { WidgetIdentifier.isUsable($0.id) ? $0 : nil }
    }

    /// The Cloudflare status the app fetched last, or `nil` when it has fetched none.
    public func statusSnapshot() -> CFStatusWidgetSnapshot? {
        load(CFStatusWidgetSnapshot.self, key: Keys.statusSnapshot, file: "status_snapshot")
    }

    /// The dashboard's "Needs Attention" list, or `nil` when the app has not shared one for this account.
    public func attentionSnapshot() -> AttentionWidgetSnapshot? {
        guard isSharedContainerAvailable, let data = userDefaults.data(forKey: scopedKey(AttentionWidgetSnapshot.storageKey)) else { return nil }
        return try? JSONDecoder().decode(AttentionWidgetSnapshot.self, from: data)
    }

    /// The app's accent colour, or the default orange when the app has not shared one.
    public func theme() -> WidgetThemeSnapshot {
        guard isSharedContainerAvailable, let data = userDefaults.data(forKey: WidgetThemeSnapshot.storageKey),
              let theme = try? JSONDecoder().decode(WidgetThemeSnapshot.self, from: data) else { return .standard }
        return theme
    }

    /// Order: the account-scoped value, the account-scoped file, then the unscoped copy older builds wrote.
    private func load<Snapshot: Decodable>(_ type: Snapshot.Type, key: String, file: String) -> Snapshot? {
        guard isSharedContainerAvailable else { return nil }
        let decoder = JSONDecoder()
        if let data = userDefaults.data(forKey: scopedKey(key)), let value = try? decoder.decode(type, from: data) {
            return value
        }
        if let fileURL = containerFolderURL?.appendingPathComponent(scopedFileName(file)),
           let data = try? Data(contentsOf: fileURL), let value = try? decoder.decode(type, from: data) {
            return value
        }
        if let data = userDefaults.data(forKey: key), let value = try? decoder.decode(type, from: data) {
            return value
        }
        return nil
    }

    /// The saved snapshot of one domain, or `nil` when the app never saved one for it.
    public func zoneSnapshot(id: String) -> ZoneWidgetSnapshot? {
        guard WidgetIdentifier.isUsable(id) else { return nil }
        return zoneSnapshotsById()[id]
    }

    /// Domains the picker offers: the app's choices (favourites, then recently opened) that have a saved
    /// snapshot. Builds without the choices list fall back to the most recently saved snapshots.
    public func zoneChoices() -> [ZoneWidgetDirectoryEntry] {
        let snapshots = zoneSnapshotsById()
        let ids = userDefaults.stringArray(forKey: scopedKey(Keys.zoneChoices))
            ?? snapshots.values.sorted { $0.lastUpdated > $1.lastUpdated }.map(\.id)
        return WidgetZoneChoices.ids(favorites: [], recents: ids.filter { snapshots[$0] != nil })
            .compactMap { snapshots[$0] }
            .map { ZoneWidgetDirectoryEntry(id: $0.id, name: $0.name) }
    }

    private func zoneSnapshotsById() -> [String: ZoneWidgetSnapshot] {
        guard isSharedContainerAvailable, let data = userDefaults.data(forKey: scopedKey(Keys.zoneSnapshotsById)) else { return [:] }
        return (try? JSONDecoder().decode([String: ZoneWidgetSnapshot].self, from: data)) ?? [:]
    }

    /// Zones the app has shared with the widget, sorted by name (counted in the diagnostics).
    public func loadZoneDirectory() -> [ZoneWidgetDirectoryEntry] {
        var entries: [ZoneWidgetDirectoryEntry] = []
        // The account-scoped list first; the app also keeps an unscoped copy of the latest list, used
        // when the account the widget knows about doesn't match (builds before the scope was shared).
        for key in [scopedKey(Keys.allZonesList), Keys.allZonesList] where entries.isEmpty {
            if let data = userDefaults.data(forKey: key),
               let list = try? JSONDecoder().decode([ZoneWidgetDirectoryEntry].self, from: data) {
                entries = list.filter { WidgetIdentifier.isUsable($0.id) }
            }
        }
        // Zones opened in the app but outside the first page of the directory.
        if let data = userDefaults.data(forKey: scopedKey(Keys.zoneSnapshotsById)),
           let all = try? JSONDecoder().decode([String: ZoneWidgetSnapshot].self, from: data) {
            for snapshot in all.values where !entries.contains(where: { $0.id == snapshot.id }) {
                entries.append(ZoneWidgetDirectoryEntry(id: snapshot.id, name: snapshot.name))
            }
        }
        return entries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
