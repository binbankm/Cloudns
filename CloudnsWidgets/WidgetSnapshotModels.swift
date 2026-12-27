import Foundation

// MARK: - Widget snapshot models

//
// Compiled into both the app and the widget extension, as two identical copies:
// `Cloudns/Core/Storage/WidgetSnapshotModels.swift` and `CloudnsWidgets/WidgetSnapshotModels.swift`
// (`SharedAppGroupTests.testModelCopiesMatch` fails if they drift apart). Pure data only: formatting
// for display lives in the widget's own files.
//
// Every number is optional. `nil` means "not known" and is shown as "—"; nothing is ever made up.
// Snapshots written by older builds (non-optional numbers, an `isSSLEnabled` flag) still decode.

/// What the zone widgets show for one domain.
public struct ZoneWidgetSnapshot: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// Cloudflare zone status (`active`, `pending`, …).
    public let status: String
    /// Plan name as Cloudflare returns it; `nil` when unknown.
    public let plan: String?
    public let requests24h: Int?
    public let bytes24h: Int?
    /// Share of requests served from cache, 0…1; `nil` without analytics or without requests.
    public let cachedRatio: Double?
    public let threats24h: Int?
    /// `true` while Cloudflare is active for the zone (not paused).
    public let isProxied: Bool
    /// When the analytics were fetched; `.distantPast` for a zone that was listed but never loaded.
    public let lastUpdated: Date

    private enum CodingKeys: String, CodingKey {
        case id, name, status, plan, requests24h, bytes24h, cachedRatio, threats24h, isProxied, lastUpdated
    }

    public init(
        id: String,
        name: String,
        status: String,
        plan: String? = nil,
        requests24h: Int? = nil,
        bytes24h: Int? = nil,
        cachedRatio: Double? = nil,
        threats24h: Int? = nil,
        isProxied: Bool,
        lastUpdated: Date
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.plan = plan
        self.requests24h = requests24h
        self.bytes24h = bytes24h
        self.cachedRatio = cachedRatio
        self.threats24h = threats24h
        self.isProxied = isProxied
        self.lastUpdated = lastUpdated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? ""
        plan = try container.decodeIfPresent(String.self, forKey: .plan)
        requests24h = try container.decodeIfPresent(Int.self, forKey: .requests24h)
        bytes24h = try container.decodeIfPresent(Int.self, forKey: .bytes24h)
        cachedRatio = try container.decodeIfPresent(Double.self, forKey: .cachedRatio)
        threats24h = try container.decodeIfPresent(Int.self, forKey: .threats24h)
        isProxied = try container.decodeIfPresent(Bool.self, forKey: .isProxied) ?? false
        lastUpdated = try container.decodeIfPresent(Date.self, forKey: .lastUpdated) ?? .distantPast
    }

    /// Stand-in for entries that carry a notice; never displayed and never linked.
    public static let placeholder = ZoneWidgetSnapshot(
        id: "placeholder-zone-id", name: "example.com", status: "active", isProxied: false, lastUpdated: .distantPast
    )
}

// MARK: - Zone Directory

/// Minimal zone record the app shares with the widget (picker rows, diagnostics count).
public struct ZoneWidgetDirectoryEntry: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

// MARK: - Worker Widget Snapshot

/// What the Worker widgets show for one script.
public struct WorkerWidgetSnapshot: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let requests24h: Int?
    public let errors24h: Int?
    /// Median CPU time per request in milliseconds; `nil` when Cloudflare reported none.
    public let cpuTimeMs: Double?
    /// Share of requests without an error, 0…1; `nil` without requests.
    public let successRate: Double?
    public let lastUpdated: Date

    private enum CodingKeys: String, CodingKey {
        case id, name, requests24h, errors24h, cpuTimeMs, successRate, lastUpdated
    }

    public init(
        id: String,
        name: String,
        requests24h: Int? = nil,
        errors24h: Int? = nil,
        cpuTimeMs: Double? = nil,
        successRate: Double? = nil,
        lastUpdated: Date
    ) {
        self.id = id
        self.name = name
        self.requests24h = requests24h
        self.errors24h = errors24h
        self.cpuTimeMs = cpuTimeMs
        self.successRate = successRate
        self.lastUpdated = lastUpdated
    }

    public static let placeholder = WorkerWidgetSnapshot(id: "placeholder-worker", name: "worker", lastUpdated: .distantPast)
}

// MARK: - Pages Widget Snapshot

/// What the Pages widgets show for one project.
public struct PagesWidgetSnapshot: Codable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// `*.pages.dev` address as Cloudflare returns it; `nil` when not reported.
    public let subdomain: String?
    public let productionBranch: String?
    /// Stage status of the latest deployment (`success`, `failure`, `active`, …).
    public let latestStatus: String
    public let requests24h: Int?
    public let errors24h: Int?
    public let lastUpdated: Date

    private enum CodingKeys: String, CodingKey {
        case id, name, subdomain, productionBranch, latestStatus, requests24h, errors24h, lastUpdated
    }

    public init(
        id: String,
        name: String,
        subdomain: String? = nil,
        productionBranch: String? = nil,
        latestStatus: String,
        requests24h: Int? = nil,
        errors24h: Int? = nil,
        lastUpdated: Date
    ) {
        self.id = id
        self.name = name
        self.subdomain = subdomain
        self.productionBranch = productionBranch
        self.latestStatus = latestStatus
        self.requests24h = requests24h
        self.errors24h = errors24h
        self.lastUpdated = lastUpdated
    }

    public static let placeholder = PagesWidgetSnapshot(id: "placeholder-pages", name: "pages", latestStatus: "", lastUpdated: .distantPast)
}

// MARK: - CF Status Widget Snapshot

/// The Cloudflare Statuspage summary the status widgets show.
public struct CFStatusWidgetSnapshot: Codable, Sendable {
    /// Statuspage indicator: `none`, `minor`, `major` or `critical`.
    public let indicator: String
    public let description: String
    public let activeIncidentsCount: Int
    public let latestIncidentTitle: String?
    public let lastUpdated: Date

    private enum CodingKeys: String, CodingKey {
        case indicator, description, activeIncidentsCount, latestIncidentTitle, lastUpdated
    }

    public init(indicator: String, description: String, activeIncidentsCount: Int, latestIncidentTitle: String?, lastUpdated: Date) {
        self.indicator = indicator
        self.description = description
        self.activeIncidentsCount = activeIncidentsCount
        self.latestIncidentTitle = latestIncidentTitle
        self.lastUpdated = lastUpdated
    }

    public var isOperational: Bool {
        (indicator == "none" || indicator.isEmpty) && activeIncidentsCount == 0
    }

    /// Stand-in for entries that carry a notice; never displayed.
    public static let placeholder = CFStatusWidgetSnapshot(
        indicator: "none", description: "", activeIncidentsCount: 0, latestIncidentTitle: nil, lastUpdated: .distantPast
    )
}

// MARK: - Widget Theme

/// The app's accent colour as hex values for light and dark mode, so the widgets follow the theme.
/// Shared by all accounts (it is an appearance setting, not account data).
public struct WidgetThemeSnapshot: Codable, Equatable, Sendable {
    /// App Group key the app writes and the widget reads.
    public static let storageKey = "cloudns.widget.theme"

    /// `#RRGGBB` used in light mode.
    public let light: String
    /// `#RRGGBB` used in dark mode.
    public let dark: String

    private enum CodingKeys: String, CodingKey {
        case light, dark
    }

    public init(light: String, dark: String) {
        self.light = light
        self.dark = dark
    }

    /// Cloudflare Orange, the app's default theme (`AppThemeColor.orange`).
    public static let standard = WidgetThemeSnapshot(light: "#B35004", dark: "#F57F1F")
}

// MARK: - Needs Attention Widget Snapshot

/// The dashboard's "Needs Attention" list as the attention widget shows it.
public struct AttentionWidgetSnapshot: Codable, Sendable {
    /// App Group key (account-scoped like the other snapshots).
    public static let storageKey = "cloudns.widget.attention.snapshot"

    /// One flagged item, in the dashboard's order of urgency.
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        /// Same values as `DashboardAttentionItem.Kind` (`pendingZone`, `failedDeployment`, …).
        public let kind: String
        /// Zone id, Pages project name or incident id.
        public let targetId: String
        /// Zone name, project name or incident title, shown as is.
        public let title: String

        public var id: String { "\(kind)_\(targetId)" }

        private enum CodingKeys: String, CodingKey {
            case kind, targetId, title
        }

        public init(kind: String, targetId: String, title: String) {
            self.kind = kind
            self.targetId = targetId
            self.title = title
        }
    }

    /// Most items kept; the widget shows as many as fit and the total count.
    public static let itemLimit = 8

    public let items: [Item]
    /// All flagged items, including those beyond `itemLimit`.
    public let totalCount: Int
    public let lastUpdated: Date

    private enum CodingKeys: String, CodingKey {
        case items, totalCount, lastUpdated
    }

    public init(items: [Item], totalCount: Int, lastUpdated: Date) {
        self.items = Array(items.prefix(Self.itemLimit))
        self.totalCount = max(totalCount, self.items.count)
        self.lastUpdated = lastUpdated
    }

    /// Stand-in for entries that carry a notice; never displayed.
    public static let placeholder = AttentionWidgetSnapshot(items: [], totalCount: 0, lastUpdated: .distantPast)
}
