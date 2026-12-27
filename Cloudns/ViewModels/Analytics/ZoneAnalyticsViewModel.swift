import Combine
import Foundation
import SwiftUI

nonisolated struct ZoneAnalyticsSnapshot: Codable, Sendable {
    let dataPoints: [AnalyticsDataPoint]
    let mapDataPoints: [CountryDataPoint]
    let loadedDays: Int
}

@MainActor
final class ZoneAnalyticsViewModel: BaseLoadableViewModel {
    @Published var dataPoints: [AnalyticsDataPoint] = []
    @Published var mapDataPoints: [CountryDataPoint] = []
    @Published var loadedDays: Int = 30

    private let analyticsService: AnalyticsServiceProtocol

    init(analyticsService: AnalyticsServiceProtocol = AnalyticsService.shared) {
        self.analyticsService = analyticsService
        super.init()
    }

    func resetState() {
        self.dataPoints = []
        self.mapDataPoints = []
        self.resetLoadingState()
    }

    // Aggregated Metrics
    var totalRequests: Int {
        dataPoints.reduce(0) { $0 + $1.sum.requests }
    }

    var totalCachedRequests: Int {
        dataPoints.reduce(0) { $0 + $1.sum.cachedRequests }
    }

    var totalBandwidthBytes: Int {
        dataPoints.reduce(0) { $0 + $1.sum.bytes }
    }

    var totalCachedBandwidthBytes: Int {
        dataPoints.reduce(0) { $0 + $1.sum.cachedBytes }
    }

    var cachedRatio: Double {
        guard totalRequests > 0 else { return 0 }
        return Double(totalCachedRequests) / Double(totalRequests)
    }

    private func cacheKey(zoneTag: String, days: Int) -> String {
        "zone_analytics_\(zoneTag)_\(days)"
    }

    func fetchAnalytics(zoneTag: String, days: Int, isRefresh: Bool = false) async {
        let scopedKey = SWRCacheStore.accountScopedKey(cacheKey(zoneTag: zoneTag, days: days))

        if !hasFetchedData, let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: ZoneAnalyticsSnapshot.self) {
            await MainActor.run {
                self.dataPoints = cached.dataPoints
                self.mapDataPoints = cached.mapDataPoints
                self.loadedDays = cached.loadedDays
                self.hasFetchedData = true
            }
        }

        await executeLoadingTask(clearError: true) {
            let result = try await self.analyticsService.fetchGraphQLAnalytics(zoneTag: zoneTag, days: days)
            guard let zones = result.viewer.zones, let zone = zones.first else {
                throw APIError.cloudflareError("Analytics data not available.")
            }
            do {
                let groups = zone.httpRequests1dGroups ?? zone.httpRequests1hGroups ?? []
                self.dataPoints = groups

                // Aggregate countryMap across all time buckets
                var countryAgg: [String: Int] = [:]
                for group in groups {
                    if let entries = group.sum.countryMap {
                        for entry in entries {
                            if let code = entry.clientCountryName, let reqs = entry.requests, reqs > 0 {
                                countryAgg[code, default: 0] += reqs
                            }
                        }
                    }
                }

                self.mapDataPoints = countryAgg.map { (code, count) in
                    CountryDataPoint(
                        dimensions: CountryDimensions(clientCountryName: code),
                        count: count,
                        sum: CountrySum(requests: count)
                    )
                }.sorted { ($0.count ?? 0) > ($1.count ?? 0) }

                self.loadedDays = days

                let snapshot = ZoneAnalyticsSnapshot(
                    dataPoints: self.dataPoints,
                    mapDataPoints: self.mapDataPoints,
                    loadedDays: days
                )
                await SWRCacheStore.shared.set(snapshot, forKey: scopedKey)
                self.syncAnalyticsToWidget(zoneTag: zoneTag)
            }
        }
    }

    /// Shares the 24-hour totals with the zone widget (only for a zone that already has a snapshot).
    private func syncAnalyticsToWidget(zoneTag: String) {
        guard loadedDays == 1 else { return }
        WidgetDataStore.shared.updateZoneTraffic(zoneId: zoneTag, totals: WidgetSnapshotBuilder.ZoneTotals(dataPoints))
    }
}
