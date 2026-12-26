import Foundation

// MARK: - Widget snapshot builder

/// Turns Cloudflare data into the snapshots the widgets show. Pure functions: nothing is fetched or saved.
///
/// Numbers that are not known stay `nil` (the widget shows "—"). Nothing is defaulted to a plausible
/// value, and `lastUpdated` only moves when analytics really arrived.
enum WidgetSnapshotBuilder {
    // MARK: Zone

    /// Requests, bytes, cached requests and threats summed over the 24 hours of analytics.
    struct ZoneTotals: Equatable, Sendable {
        var requests = 0
        var bytes = 0
        var cachedRequests = 0
        /// `nil` when Cloudflare returned no threat counts at all.
        var threats: Int?

        init(requests: Int = 0, bytes: Int = 0, cachedRequests: Int = 0, threats: Int? = nil) {
            self.requests = requests
            self.bytes = bytes
            self.cachedRequests = cachedRequests
            self.threats = threats
        }

        init(_ points: [AnalyticsDataPoint]) {
            for point in points {
                requests += point.sum.requests
                bytes += point.sum.bytes
                cachedRequests += point.sum.cachedRequests
                if let count = point.sum.threats {
                    threats = (threats ?? 0) + count
                }
            }
        }

        /// Share of cached requests; `nil` without requests (0 of 0 is not 0 %).
        var cachedRatio: Double? {
            requests > 0 ? Double(cachedRequests) / Double(requests) : nil
        }
    }

    /// The zone's own fields with `totals` (fetched `now`), or with the numbers of `previous` when no
    /// analytics arrived (a zone never loaded keeps `nil` numbers and `.distantPast`).
    static func zone(_ zone: Zone, totals: ZoneTotals?, previous: ZoneWidgetSnapshot?, now: Date = Date()) -> ZoneWidgetSnapshot {
        let kept = previous?.id == zone.id ? previous : nil
        return ZoneWidgetSnapshot(
            id: zone.id,
            name: zone.name,
            status: zone.status,
            plan: zone.plan?.name,
            requests24h: totals?.requests ?? kept?.requests24h,
            bytes24h: totals?.bytes ?? kept?.bytes24h,
            cachedRatio: totals.map(\.cachedRatio) ?? kept?.cachedRatio,
            threats24h: totals.map(\.threats) ?? kept?.threats24h,
            isProxied: !zone.paused,
            lastUpdated: totals == nil ? (kept?.lastUpdated ?? .distantPast) : now
        )
    }

    /// New analytics for a zone already saved (`base`), keeping its name, status and plan.
    static func zone(_ base: ZoneWidgetSnapshot, totals: ZoneTotals, now: Date = Date()) -> ZoneWidgetSnapshot {
        ZoneWidgetSnapshot(
            id: base.id,
            name: base.name,
            status: base.status,
            plan: base.plan,
            requests24h: totals.requests,
            bytes24h: totals.bytes,
            cachedRatio: totals.cachedRatio,
            threats24h: totals.threats,
            isProxied: base.isProxied,
            lastUpdated: now
        )
    }

    // MARK: Worker

    /// A Worker with its 24-hour analytics (`items`, fetched `now`), or with the numbers of `previous`
    /// when none arrived.
    static func worker(scriptName: String, items: [WorkerAnalyticsItem]?, previous: WorkerWidgetSnapshot?, now: Date = Date()) -> WorkerWidgetSnapshot {
        let kept = previous?.id == scriptName ? previous : nil
        guard let items else {
            return WorkerWidgetSnapshot(
                id: scriptName,
                name: scriptName,
                requests24h: kept?.requests24h,
                errors24h: kept?.errors24h,
                cpuTimeMs: kept?.cpuTimeMs,
                successRate: kept?.successRate,
                lastUpdated: kept?.lastUpdated ?? .distantPast
            )
        }
        let requests = items.reduce(0) { $0 + ($1.sum?.requests ?? 0) }
        let errors = items.reduce(0) { $0 + ($1.sum?.errors ?? 0) }
        // Cloudflare reports CPU time in microseconds; the last bucket's median is the freshest.
        let cpuMicroseconds = items.compactMap { $0.quantiles?.cpuTimeP50 }.last
        return WorkerWidgetSnapshot(
            id: scriptName,
            name: scriptName,
            requests24h: requests,
            errors24h: errors,
            cpuTimeMs: cpuMicroseconds.map { $0 / 1_000 },
            successRate: requests > 0 ? Double(max(0, requests - errors)) / Double(requests) : nil,
            lastUpdated: now
        )
    }

    // MARK: Pages

    /// A Pages project with its 24-hour analytics (`items`, fetched `now`), or with the numbers of
    /// `previous` when none arrived. The address and branch are Cloudflare's own, never guessed.
    static func pages(_ project: PagesProject, items: [WorkerAnalyticsItem]?, previous: PagesWidgetSnapshot?, now: Date = Date()) -> PagesWidgetSnapshot {
        let kept = previous?.id == project.id ? previous : nil
        return PagesWidgetSnapshot(
            id: project.id,
            name: project.name,
            subdomain: project.subdomain,
            productionBranch: project.productionBranch,
            latestStatus: project.latestDeploymentStageStatus,
            requests24h: items.map { $0.reduce(0) { $0 + ($1.sum?.requests ?? 0) } } ?? kept?.requests24h,
            errors24h: items.map { $0.reduce(0) { $0 + ($1.sum?.errors ?? 0) } } ?? kept?.errors24h,
            lastUpdated: items == nil ? (kept?.lastUpdated ?? .distantPast) : now
        )
    }

    // MARK: Needs Attention

    /// The dashboard's "Needs Attention" items, in the same order of urgency.
    static func attention(_ items: [DashboardAttentionItem], now: Date = Date()) -> AttentionWidgetSnapshot {
        AttentionWidgetSnapshot(
            items: items.map { AttentionWidgetSnapshot.Item(kind: $0.kind.rawValue, targetId: $0.targetId, title: $0.title) },
            totalCount: items.count,
            lastUpdated: now
        )
    }

    // MARK: Status

    /// The status widget's snapshot; `nil` when Cloudflare's summary carried no overall status.
    static func status(_ summary: CFStatusSummary, now: Date = Date()) -> CFStatusWidgetSnapshot? {
        guard let status = summary.status else { return nil }
        return CFStatusWidgetSnapshot(
            indicator: status.indicator,
            description: status.description,
            activeIncidentsCount: summary.incidents?.count ?? 0,
            latestIncidentTitle: summary.incidents?.first?.name,
            lastUpdated: now
        )
    }
}
