import Foundation

// MARK: - Widget data sharing

//
// This file is compiled into both the app and the widget extension (an identical copy lives at
// `CloudnsWidgets/WidgetSharing.swift`; `SharedAppGroupTests.testCopiesMatch` fails if the two drift apart).

/// Finds the App Group container that the app and its widget share.
///
/// Cloudns must work however it is signed: a free Apple ID (SideStore, AltStore and similar tools,
/// which rename the bundle id and the groups), a personal developer certificate with its profile
/// (LcSign and similar tools), or an enterprise certificate. Each half only gets the groups its
/// embedded provisioning profile grants, so nothing here relies on a fixed group, team or bundle id:
/// the project's own group is tried first, then the groups the embedded profiles really list.
enum SharedAppGroup {
    static let defaultIdentifier = "group.com.lbyan.Cloudns"
    static let entitlementKey = "com.apple.security.application-groups"

    /// The group whose container this process can open, or `nil` when there is none.
    static let currentIdentifier: String? = resolve(
        profileGroups: ownProfileGroups,
        peerGroups: peerProfileGroups,
        containerExists: { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    )

    /// App Groups in this process's own embedded profile (empty for unsigned and Xcode builds).
    static let ownProfileGroups: [String] = profileGroups(in: Bundle.main)

    /// App Groups in the other half's profile: the widget's when running in the app, the app's when
    /// running in the widget. Each half is signed with its own profile, so they can differ.
    static let peerProfileGroups: [String] = peerProfileURL(from: Bundle.main.bundleURL)
        .flatMap { try? Data(contentsOf: $0) }
        .map(groups(fromProvisioningProfile:)) ?? []

    /// File name of the widget extension inside the app's PlugIns folder.
    static let widgetExtensionName = "CloudnsWidgets.appex"

    /// Where the other half's embedded profile lives, seen from `bundleURL`.
    static func peerProfileURL(from bundleURL: URL) -> URL? {
        if bundleURL.pathExtension == "appex" {
            // Cloudns.app/PlugIns/CloudnsWidgets.appex -> Cloudns.app/embedded.mobileprovision
            return bundleURL.deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("embedded.mobileprovision")
        }
        return bundleURL.appendingPathComponent("PlugIns").appendingPathComponent(widgetExtensionName)
            .appendingPathComponent("embedded.mobileprovision")
    }

    static var isAvailable: Bool { currentIdentifier != nil }

    /// Order tried: the project's own group, then groups from the embedded profile that still mention
    /// the app (signers usually append their team id), then any other group the profile lists.
    /// Wildcard entries are skipped: a container can only be opened by its exact name.
    ///
    /// When the other half's profile is known, groups both profiles grant come first, so the app and
    /// the widget never settle on two different containers while a common one exists.
    static func resolve(profileGroups: [String], peerGroups: [String] = [], containerExists: (String) -> Bool) -> String? {
        let concrete = profileGroups.filter { !$0.contains("*") && $0 != defaultIdentifier }
        // Sorted, so both halves pick the same group even when their profiles list the groups in another order.
        let shared = concrete.filter { peerGroups.contains($0) }.sorted()
        let related = concrete.filter { $0.localizedCaseInsensitiveContains("com.lbyan.Cloudns") }
        let others = concrete.filter { !$0.localizedCaseInsensitiveContains("com.lbyan.Cloudns") }
        var seen = Set<String>()
        for candidate in [defaultIdentifier] + shared + related + others where seen.insert(candidate).inserted {
            if containerExists(candidate) { return candidate }
        }
        return nil
    }

    /// How the two halves' profiles compare, for the diagnostics row in Settings.
    enum ProfileMatch: Equatable, Sendable {
        /// Neither half carries a profile (unsigned or Xcode build); nothing to compare.
        case noProfiles
        /// Only one half carries a profile.
        case peerMissing
        /// `group` is granted to both halves.
        case shared(group: String)
        /// Both have profiles but `group` isn't in the other half's.
        case mismatch
    }

    static func profileMatch(own: [String], peer: [String], group: String?) -> ProfileMatch {
        if own.isEmpty, peer.isEmpty { return .noProfiles }
        if own.isEmpty || peer.isEmpty { return .peerMissing }
        guard let group, peer.contains(group) else { return .mismatch }
        return .shared(group: group)
    }

    static func profileGroups(in bundle: Bundle) -> [String] {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return [] }
        return groups(fromProvisioningProfile: data)
    }

    /// A provisioning profile is a signed CMS envelope around an XML property list; the plist is stored
    /// as plain text inside it, so it can be cut out without a CMS decoder.
    static func groups(fromProvisioningProfile data: Data) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound ..< data.endIndex) else { return [] }
        let plistData = data.subdata(in: start.lowerBound ..< end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
        return entitlements[entitlementKey] as? [String] ?? []
    }
}

// MARK: - Widget notices

/// Why a placed widget has nothing real to show; the widget then explains it instead of showing numbers.
enum WidgetNotice: String, CaseIterable, Codable, Sendable {
    /// No shared container: the app and the widget can't see each other's data.
    case sharingUnavailable = "cloudns.notice.sharing-unavailable"
    /// Sharing works but the app hasn't saved anything yet (never signed in, or signed out).
    case openAppFirst = "cloudns.notice.open-app"

    /// What a placed widget shows: `nil` means real data. The gallery preview always gets sample data.
    static func forWidget(isPreview: Bool, isSharingAvailable: Bool, hasData: Bool) -> WidgetNotice? {
        if isPreview { return nil }
        if !isSharingAvailable { return .sharingUnavailable }
        return hasData ? nil : .openAppFirst
    }

    /// Source text of the title; the widget looks it up in its own string catalog (the extension's
    /// main bundle is not where SwiftUI previews and snapshot tests find widget strings).
    var titleKey: String {
        switch self {
        case .sharingUnavailable:
            return "Widget can't read Cloudns data"
        case .openAppFirst:
            return "Open Cloudns and sign in first"
        }
    }

    /// Source text of the explanation, looked up like `titleKey`.
    var detailKey: String {
        switch self {
        case .sharingUnavailable:
            return "The signing tool didn't keep the App Group. Re-sign Cloudns with App Groups enabled."
        case .openAppFirst:
            return "Open the Dashboard once so the widget gets your domains."
        }
    }

    var title: String {
        switch self {
        case .sharingUnavailable:
            return String(localized: "Widget can't read Cloudns data")
        case .openAppFirst:
            return String(localized: "Open Cloudns and sign in first")
        }
    }

    var detail: String {
        switch self {
        case .sharingUnavailable:
            return String(localized: "The signing tool didn't keep the App Group. Re-sign Cloudns with App Groups enabled.")
        case .openAppFirst:
            return String(localized: "Open the Dashboard once so the widget gets your domains.")
        }
    }
}

// MARK: - Resource identifiers

/// Ids that only ever appear in sample or notice content, never in a real Cloudflare resource.
/// They must not reach a deep link or an API request.
enum WidgetIdentifier {
    private static let placeholderPrefixes = ["placeholder", "preview", "cloudns.notice.", "demo-mode-placeholder"]

    static func isPlaceholder(_ id: String) -> Bool {
        let lower = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.isEmpty || placeholderPrefixes.contains { lower.hasPrefix($0) }
    }

    /// Not a placeholder, and shaped like a Cloudflare id or name: ASCII letters, digits, `-`, `_`, `.`.
    static func isUsable(_ id: String) -> Bool {
        guard !isPlaceholder(id), id.count <= 128 else { return false }
        return id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
    }
}

/// Links a widget opens. A placeholder or malformed id opens the app's home instead of a resource.
enum WidgetLink {
    static let home = URL(string: "cloudns://")

    static func zone(_ id: String) -> URL? {
        link("cloudns://zone/", id)
    }

    static func worker(_ id: String) -> URL? {
        link("cloudns://developer/workers/", id)
    }

    static func pages(_ id: String) -> URL? {
        link("cloudns://developer/pages/", id)
    }

    private static func link(_ prefix: String, _ id: String) -> URL? {
        WidgetIdentifier.isUsable(id) ? URL(string: prefix + id) : home
    }
}

// MARK: - Zone choices (iOS 17 widget picker)

/// Which domains the zone widget's picker offers and what a configured widget ends up showing.
///
/// The app keeps one snapshot for each offered domain; the picker and the widget only read those
/// snapshots, so choosing a domain never needs the network or the Keychain.
enum WidgetZoneChoices {
    /// Most domains offered (favourites first, then recently opened).
    static let limit = 10

    /// Favourites first, then recently opened domains, without duplicates or unusable ids.
    static func ids(favorites: [String], recents: [String], limit: Int = limit) -> [String] {
        var seen = Set<String>()
        return (favorites + recents)
            .filter { WidgetIdentifier.isUsable($0) && seen.insert($0).inserted }
            .prefix(max(0, limit))
            .map { $0 }
    }

    /// Picker rows for the saved choices. Never empty: without choices a single notice row explains why;
    /// its id is a placeholder, so `resolve` never treats it as a real domain.
    static func pickerRows(isSharingAvailable: Bool, choices: [ZoneWidgetDirectoryEntry]) -> [ZoneWidgetDirectoryEntry] {
        guard isSharingAvailable else {
            return [ZoneWidgetDirectoryEntry(id: WidgetNotice.sharingUnavailable.rawValue, name: WidgetNotice.sharingUnavailable.title)]
        }
        let usable = choices.filter { WidgetIdentifier.isUsable($0.id) }
        guard !usable.isEmpty else {
            return [ZoneWidgetDirectoryEntry(id: WidgetNotice.openAppFirst.rawValue, name: WidgetNotice.openAppFirst.title)]
        }
        return usable
    }

    /// What a zone widget shows: the chosen domain's snapshot, else the domain synced last, else a notice.
    /// A notice row, an unknown id or a domain without a snapshot all fall back to the last synced domain,
    /// so a configured widget is never left on a placeholder.
    static func resolve(
        choiceId: String?,
        isSharingAvailable: Bool,
        snapshot: (String) -> ZoneWidgetSnapshot?,
        latest: ZoneWidgetSnapshot?
    ) -> (snapshot: ZoneWidgetSnapshot?, notice: WidgetNotice?) {
        guard isSharingAvailable else { return (nil, .sharingUnavailable) }
        if let choiceId, WidgetIdentifier.isUsable(choiceId), let chosen = snapshot(choiceId) {
            return (chosen, nil)
        }
        if let latest, WidgetIdentifier.isUsable(latest.id) {
            return (latest, nil)
        }
        return (nil, .openAppFirst)
    }
}

// MARK: - Diagnostics

/// What the widget extension last did in the shared container, written by the widget and shown
/// in the app's Feedback & Diagnostics page. If the app never sees it, the two halves are not using
/// the same container.
struct WidgetDiagnostics: Codable, Equatable, Sendable {
    enum Event: String, Codable, Sendable {
        case snapshot
        case timeline
    }

    /// What the zone widget's last timeline showed: real data (with the time that data was saved) or a notice.
    struct Outcome: Codable, Equatable, Sendable {
        var notice: WidgetNotice?
        var dataUpdated: Date?
    }

    static let storageKey = "cloudns.widget.diagnostics"

    /// The App Group the widget opened.
    var group: String?
    /// When each kind of request last ran in the widget.
    var events: [Event: Date] = [:]
    /// Domains the widget found in the shared data at its last read.
    var zoneCount: Int = 0
    /// Result of the zone widget's last timeline; `nil` until it has run.
    var lastOutcome: Outcome?

    var lastActivity: Date? {
        events.values.max()
    }

    func recording(_ event: Event, group: String?, zoneCount: Int, outcome: Outcome? = nil, at date: Date) -> WidgetDiagnostics {
        var next = self
        next.group = group
        next.events[event] = date
        next.zoneCount = zoneCount
        if let outcome {
            next.lastOutcome = outcome
        }
        return next
    }
}
