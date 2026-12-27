import Foundation

// MARK: - Traffic analytics

/// 24-hour fleet totals for the traffic card and the per-zone sparklines of recent domains.
extension DashboardViewModel {
    public var totalFleetRequests24h: Double {
        fleetMetrics.reduce(0) { $0 + $1.requests }
    }

    public var totalFleetBandwidth24h: Double {
        fleetMetrics.reduce(0) { $0 + $1.bytes }
    }

    public var averageCacheHitRate24h: Double {
        let totalReqs = totalFleetRequests24h
        guard totalReqs > 0 else { return 0 }
        let totalCached = fleetMetrics.reduce(0) { $0 + $1.cachedRequests }
        return min(1.0, totalCached / totalReqs)
    }

    public var totalThreats24h: Double {
        fleetMetrics.reduce(0) { $0 + $1.threats }
    }

    /// True when the chart has points but every metric is zero: the card collapses to the
    /// "No Traffic Data" row instead of drawing a flat line.
    var fleetMetricsAllZero: Bool {
        !fleetMetrics.isEmpty && totalFleetRequests24h == 0 && totalFleetBandwidth24h == 0 && totalThreats24h == 0
    }

    /// Fetches the fleet chart for the current generation; the traffic card's retry calls this
    /// with the live generation.
    public func fetchFleetAnalytics() {
        fetchFleetAnalytics(generation: loadGeneration)
    }

    func fetchFleetAnalytics(generation: Int) {
        let activeZoneIds = zones.filter { $0.status.lowercased() == "active" }.map { $0.id }
        guard !activeZoneIds.isEmpty else {
            fleetMetrics = []
            fleetAnalyticsFailed = false
            fleetAnalyticsSettled = true
            return
        }

        Task {
            isFetchingFleetAnalytics = true
            defer {
                if generation == loadGeneration {
                    isFetchingFleetAnalytics = false
                    fleetAnalyticsSettled = true
                }
            }
            do {
                let metrics = try await dashboardService.getFleetMetrics(zoneTags: activeZoneIds)
                guard generation == loadGeneration else { return }
                // A successful empty answer replaces the old chart: keeping it would show
                // traffic that no longer exists.
                fleetMetrics = metrics
                fleetAnalyticsFailed = false
                if !metrics.isEmpty {
                    let chartKey = SWRCacheStore.accountScopedKey("dashboard_fleet_metrics")
                    await SWRCacheStore.shared.set(metrics, forKey: chartKey)
                }
            } catch is CancellationError {
                return
            } catch {
                guard generation == loadGeneration else { return }
                // Keep any chart already on screen; the card offers a retry when there is none.
                fleetAnalyticsFailed = true
            }
        }
    }

    func fetchRecentSparklines() {
        let activeRecentIds = recentZones.filter { $0.status.lowercased() == "active" }.map { $0.id }
        guard !activeRecentIds.isEmpty else { return }
        // The dashboard reappears on every tab switch; refetch at most every five minutes
        // for the same zones.
        if activeRecentIds == lastSparklineZoneIds, let last = lastSparklineFetchAt,
           Date().timeIntervalSince(last) < 300 {
            return
        }
        lastSparklineZoneIds = activeRecentIds
        lastSparklineFetchAt = Date()
        let generation = loadGeneration

        Task {
            var cachedMap: [String: ZoneSparklineCache] = [:]
            for id in activeRecentIds {
                let scopedKey = SWRCacheStore.accountScopedKey("zone_sparkline_\(id)")
                if let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: ZoneSparklineCache.self) {
                    cachedMap[id] = cached
                }
            }
            guard generation == loadGeneration else { return }
            if !cachedMap.isEmpty {
                sparklines.merge(cachedMap) { _, new in new }
            }

            if let batchMap = try? await dashboardService.getSparklines(zoneTags: activeRecentIds) {
                guard generation == loadGeneration else { return }
                sparklines.merge(batchMap) { _, new in new }
                for (id, cache) in batchMap {
                    let scopedKey = SWRCacheStore.accountScopedKey("zone_sparkline_\(id)")
                    await SWRCacheStore.shared.setMemoryOnly(cache, forKey: scopedKey)
                }
            }
        }
    }
}
