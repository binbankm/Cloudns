import Foundation

// MARK: - Display formatting

// How the widgets write snapshot numbers. A value that is not known (`nil`) is shown as
// `WidgetNumberFormat.missing`, never as a made-up zero or percentage.

extension WidgetNumberFormat {
    /// Shown for a value that is not known.
    static let missing = "—"

    static func compact(_ value: Int?) -> String {
        value.map { compact($0) } ?? missing
    }

    static func bytes(_ value: Int?) -> String {
        value.map { bytes($0) } ?? missing
    }

    /// Whole percent for a 0…1 ratio (`0.845` → `84%`).
    static func percent(_ ratio: Double?) -> String {
        ratio.map { "\(Int(($0 * 100).rounded(.down)))%" } ?? missing
    }

    /// One decimal percent for a 0…1 ratio (`0.9975` → `99.8%`).
    static func precisePercent(_ ratio: Double?) -> String {
        ratio.map { String(format: "%.1f%%", $0 * 100) } ?? missing
    }

    /// CPU time: milliseconds below a second, seconds above.
    static func duration(milliseconds: Double?) -> String {
        guard let milliseconds else { return missing }
        return milliseconds >= 1_000 ? String(format: "%.1fs", milliseconds / 1_000) : String(format: "%.1fms", milliseconds)
    }

    /// Plain text (a branch or an address), or `missing` when empty.
    static func text(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return missing }
        return value
    }
}

extension ZoneWidgetSnapshot {
    var formattedRequests: String { WidgetNumberFormat.compact(requests24h) }
    var formattedBytes: String { WidgetNumberFormat.bytes(bytes24h) }
    var formattedThreats: String { WidgetNumberFormat.compact(threats24h) }
    var formattedCachedRatio: String { WidgetNumberFormat.percent(cachedRatio) }
}

extension WorkerWidgetSnapshot {
    var formattedRequests: String { WidgetNumberFormat.compact(requests24h) }
    var formattedErrors: String { WidgetNumberFormat.compact(errors24h) }
    var formattedSuccessRate: String { WidgetNumberFormat.precisePercent(successRate) }
    var formattedCpuTime: String { WidgetNumberFormat.duration(milliseconds: cpuTimeMs) }
}

extension PagesWidgetSnapshot {
    var formattedRequests: String { WidgetNumberFormat.compact(requests24h) }
    var formattedErrors: String { WidgetNumberFormat.compact(errors24h) }
    var formattedBranch: String { WidgetNumberFormat.text(productionBranch) }
    var formattedSubdomain: String { WidgetNumberFormat.text(subdomain) }
}

// MARK: - Gallery samples

// Realistic, current sample data for the widget gallery and placeholders only; a placed widget
// shows the app's snapshot or a notice, never these.

extension WorkerWidgetSnapshot {
    static func preview(now: Date = Date()) -> WorkerWidgetSnapshot {
        WorkerWidgetSnapshot(id: "preview-worker", name: "api-gateway", requests24h: 84_200, errors24h: 12,
                             cpuTimeMs: 2.4, successRate: 0.999, lastUpdated: now)
    }
}

extension PagesWidgetSnapshot {
    static func preview(now: Date = Date()) -> PagesWidgetSnapshot {
        PagesWidgetSnapshot(id: "preview-pages", name: "docs", subdomain: "docs.pages.dev", productionBranch: "main",
                            latestStatus: "success", requests24h: 42_100, errors24h: 3, lastUpdated: now)
    }
}

extension CFStatusWidgetSnapshot {
    static func preview(now: Date = Date()) -> CFStatusWidgetSnapshot {
        CFStatusWidgetSnapshot(indicator: "none", description: "All Systems Operational", activeIncidentsCount: 0,
                               latestIncidentTitle: nil, lastUpdated: now)
    }
}
