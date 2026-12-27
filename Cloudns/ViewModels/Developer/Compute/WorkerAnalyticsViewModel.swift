import Combine
import Foundation
import SwiftUI

nonisolated struct AggregatedWorkerDataPoint: Codable, Identifiable, Equatable, Sendable {
    var id: String { timestamp }
    let timestamp: String
    let date: Date
    let requests: Int
    let errors: Int
    let subrequests: Int
    let cpuP50: Double
    let cpuP99: Double
}

nonisolated struct WorkerAnalyticsSnapshot: Codable, Sendable {
    let dataPoints: [AggregatedWorkerDataPoint]
    let totalRequests: Int
    let totalErrors: Int
    let totalSubrequests: Int
    let avgCpuP50: Double
    let maxCpuP99: Double
    let loadedDays: Int
}

@MainActor
final class WorkerAnalyticsViewModel: BaseLoadableViewModel {
    let accountId: String
    let scriptName: String
    private let analyticsService: AnalyticsServiceProtocol

    @Published var selectedDays: Int = 1
    @Published var loadedDays: Int = 1
    @Published var dataPoints: [AggregatedWorkerDataPoint] = []
    @Published var totalRequests: Int = 0
    @Published var totalErrors: Int = 0
    @Published var totalSubrequests: Int = 0
    @Published var avgCpuP50: Double = 0
    @Published var maxCpuP99: Double = 0
    /// Latest fetch; a slower earlier range must not overwrite a newer one.
    private var fetchGeneration = 0

    var errorRatePercentage: Double {
        guard totalRequests > 0 else { return 0.0 }
        return (Double(totalErrors) / Double(totalRequests)) * 100.0
    }

    init(
        accountId: String,
        scriptName: String,
        analyticsService: AnalyticsServiceProtocol = AnalyticsService.shared
    ) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.analyticsService = analyticsService
        super.init()
    }

    private var cacheKey: String {
        "worker_analytics_\(accountId)_\(scriptName)_\(selectedDays)"
    }

    public func fetchAnalytics(isRefresh: Bool = false) async {
        fetchGeneration += 1
        let generation = fetchGeneration
        let days = selectedDays
        let scopedKey = SWRCacheStore.accountScopedKey(cacheKey)

        if !hasFetchedData, let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: WorkerAnalyticsSnapshot.self) {
            await MainActor.run {
                self.dataPoints = cached.dataPoints
                self.totalRequests = cached.totalRequests
                self.totalErrors = cached.totalErrors
                self.totalSubrequests = cached.totalSubrequests
                self.avgCpuP50 = cached.avgCpuP50
                self.maxCpuP99 = cached.maxCpuP99
                self.loadedDays = cached.loadedDays
                self.hasFetchedData = true
            }
        }

        await executeLoadingTask(clearError: true) {
            let items = try await self.analyticsService.getWorkerAnalytics(
                accountId: self.accountId,
                scriptName: self.scriptName,
                days: days
            )
            guard generation == self.fetchGeneration else { return }
            self.processAnalytics(items)
            self.loadedDays = days

            let snapshot = WorkerAnalyticsSnapshot(
                dataPoints: self.dataPoints,
                totalRequests: self.totalRequests,
                totalErrors: self.totalErrors,
                totalSubrequests: self.totalSubrequests,
                avgCpuP50: self.avgCpuP50,
                maxCpuP99: self.maxCpuP99,
                loadedDays: days
            )
            await SWRCacheStore.shared.set(snapshot, forKey: scopedKey)
        }
    }

    private func processAnalytics(_ items: [WorkerAnalyticsItem]) {
        var pointsMap: [String: (requests: Int, errors: Int, subrequests: Int, cpu50: [Double], cpu99: [Double])] = [:]

        var totReq = 0
        var totErr = 0
        var totSub = 0
        var weightedCpu50 = 0.0
        var weightedCpu50Requests = 0
        var plainCpu50: [Double] = []
        var allCpu99: [Double] = []

        for item in items {
            guard let dt = item.dimensions.datetimeHour ?? item.dimensions.datetime ?? item.dimensions.date else { continue }
            let req = item.sum?.requests ?? 0
            let err = item.sum?.errors ?? 0
            let sub = item.sum?.subrequests ?? 0

            // Cloudflare GraphQL quantiles report cpuTime in microseconds, always.
            // (A "> 50 means µs" guess turned a real 30 µs bucket into 30 ms — a
            // 1000x spike in the chart.)
            let rawP50 = (item.quantiles?.cpuTimeP50 ?? 0) / 1000.0
            let rawP99 = (item.quantiles?.cpuTimeP99 ?? 0) / 1000.0

            totReq += req
            totErr += err
            totSub += sub
            if rawP50 > 0 {
                plainCpu50.append(rawP50)
                if req > 0 {
                    weightedCpu50 += rawP50 * Double(req)
                    weightedCpu50Requests += req
                }
            }
            if rawP99 > 0 { allCpu99.append(rawP99) }

            if var existing = pointsMap[dt] {
                existing.requests += req
                existing.errors += err
                existing.subrequests += sub
                if rawP50 > 0 { existing.cpu50.append(rawP50) }
                if rawP99 > 0 { existing.cpu99.append(rawP99) }
                pointsMap[dt] = existing
            } else {
                pointsMap[dt] = (req, err, sub, rawP50 > 0 ? [rawP50] : [], rawP99 > 0 ? [rawP99] : [])
            }
        }

        self.totalRequests = totReq
        self.totalErrors = totErr
        self.totalSubrequests = totSub
        // Request-weighted mean of bucket medians; a quiet hour must not count
        // as much as the busiest one. Falls back to the plain mean when no
        // bucket reported requests alongside its quantile.
        self.avgCpuP50 = weightedCpu50Requests > 0
            ? weightedCpu50 / Double(weightedCpu50Requests)
            : (plainCpu50.isEmpty ? 0 : plainCpu50.reduce(0, +) / Double(plainCpu50.count))
        self.maxCpuP99 = allCpu99.max() ?? 0

        let sortedKeys = pointsMap.keys.sorted()
        var points: [AggregatedWorkerDataPoint] = []
        for key in sortedKeys {
            if let entry = pointsMap[key] {
                let parsedDate = DateFormatters.parseChartDate(key)
                let avg50 = entry.cpu50.isEmpty ? 0 : (entry.cpu50.reduce(0, +) / Double(entry.cpu50.count))
                let avg99 = entry.cpu99.isEmpty ? 0 : (entry.cpu99.reduce(0, +) / Double(entry.cpu99.count))
                points.append(AggregatedWorkerDataPoint(
                    timestamp: key,
                    date: parsedDate,
                    requests: entry.requests,
                    errors: entry.errors,
                    subrequests: entry.subrequests,
                    cpuP50: avg50,
                    cpuP99: avg99
                ))
            }
        }

        points.sort { $0.date < $1.date }
        self.dataPoints = Self.fillingMissingBuckets(points)
    }

    /// Cloudflare omits buckets with no invocations. Without the missing
    /// buckets the invocations line bridges straight over idle hours (as if
    /// traffic continued) and the CPU line joins across the gap. Insert
    /// explicit zero buckets between the first and last point: requests read
    /// as a true 0, and the CPU chart treats cpu == 0 as "no sample" and
    /// breaks the line instead of dipping to zero.
    private static func fillingMissingBuckets(_ points: [AggregatedWorkerDataPoint]) -> [AggregatedWorkerDataPoint] {
        guard points.count > 1, let first = points.first, let last = points.last else { return points }
        let hourly = first.timestamp.contains("T") || first.timestamp.contains(":")
        let component: Calendar.Component = hourly ? .hour : .day
        let step: TimeInterval = hourly ? 3600 : 86_400
        // Only fill when the span is a plausible number of buckets for the
        // selected range (24h / 7d / 30d, plus slack); anything else means
        // the timestamps are not a regular series and must be left alone.
        let expectedBuckets = Int((last.date.timeIntervalSince(first.date) / step).rounded()) + 1
        guard expectedBuckets > points.count, expectedBuckets <= 64 else { return points }

        var filled: [AggregatedWorkerDataPoint] = []
        filled.reserveCapacity(expectedBuckets)
        var index = 0
        var cursor = first.date
        while cursor <= last.date.addingTimeInterval(step / 2), filled.count < expectedBuckets {
            if index < points.count, abs(points[index].date.timeIntervalSince(cursor)) < step / 2 {
                filled.append(points[index])
                index += 1
            } else {
                filled.append(AggregatedWorkerDataPoint(
                    timestamp: DateFormatters.formatISO8601(cursor),
                    date: cursor,
                    requests: 0,
                    errors: 0,
                    subrequests: 0,
                    cpuP50: 0,
                    cpuP99: 0
                ))
            }
            guard let next = Calendar.current.date(byAdding: component, value: 1, to: cursor) else { break }
            cursor = next
        }
        // Never drop a real point because of alignment drift.
        if index < points.count {
            filled.append(contentsOf: points[index...])
            filled.sort { $0.date < $1.date }
        }
        return filled
    }
}
