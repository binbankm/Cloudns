import Combine
import Foundation
import SwiftUI

@MainActor
final class ZonesViewModel: BaseLoadableViewModel {
    @Published var zones: [Zone] = []
    @Published var sparklines: [String: ZoneSparklineCache] = [:]
    @Published var canLoadMore: Bool = false
    /// A page fetch failed; the list shows a retry row instead of spinning/retrying forever.
    @Published var loadMoreFailed: Bool = false
    @Published var totalCount: Int = 0
    private var currentPage: Int = 1
    /// Account the list is filtered to (`nil` = single account, no filter).
    private var filterAccountId: String?

    /// Cache key per selected account so switching accounts never shows the other account's zones.
    private var zonesCacheKey: String {
        guard let filterAccountId else { return "cloudflare_zones_list" }
        return "cloudflare_zones_list_\(filterAccountId)"
    }

    private let zoneService: ZoneServiceProtocol

    init(zoneService: ZoneServiceProtocol = ZoneService.shared) {
        self.zoneService = zoneService
        super.init()
    }

    func filteredZones(query: String) -> [Zone] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return zones
        } else {
            return zones.filter { $0.name.localizedStandardContains(trimmed) }
        }
    }

    func resetState() {
        self.zones = []
        self.sparklines = [:]
        self.totalCount = 0
        self.canLoadMore = false
        self.loadMoreFailed = false
        self.currentPage = 1
        self.resetLoadingState()
    }

    func fetchZones(isRefresh: Bool = false) async {
        if isRefresh {
            currentPage = 1
            canLoadMore = false
            loadMoreFailed = false
        }
        let accountFilter = await CloudflareAccountSelection.resolveZoneFilterAccountId(using: zoneService)
        if accountFilter != filterAccountId {
            filterAccountId = accountFilter
            zones = []
            totalCount = 0
            hasFetchedData = false
        }

        let pageInfo = ZonePageInfoBox()
        await executeSWR(
            cacheKey: zonesCacheKey,
            targetType: [Zone].self,
            onCached: { cachedZones in
                self.zones = cachedZones
                self.totalCount = cachedZones.count
                self.fetchBatchSparklines(for: cachedZones)
            },
            fetcher: {
                let (fetchedZones, info) = try await self.zoneService.getZones(
                    page: 1, perPage: 50, name: nil, status: nil, accountId: accountFilter
                )
                pageInfo.store(totalCount: info?.totalCount, totalPages: info?.totalPages)
                return fetchedZones
            },
            onFresh: { freshZones in
                self.zones = freshZones
                // Real totals from the API, not the first page's size.
                self.totalCount = pageInfo.totalCount ?? freshZones.count
                self.fetchBatchSparklines(for: freshZones)
                self.syncFirstZoneToWidget(zones: freshZones)
                self.currentPage = 2
                self.canLoadMore = (pageInfo.totalPages ?? 1) > 1
            }
        )
    }

    func loadMoreZones() async {
        guard canLoadMore && !isLoading else { return }
        loadMoreFailed = false
        await executeLoadingTask(clearError: false) {
            do {
                let (fetchedZones, resultInfo) = try await self.zoneService.getZones(
                    page: currentPage, perPage: 50, name: nil, status: nil, accountId: filterAccountId
                )
                // Pages can overlap when zones change mid-scroll; never show a domain twice.
                let knownIds = Set(self.zones.map { $0.id })
                let newZones = fetchedZones.filter { !knownIds.contains($0.id) }
                self.zones.append(contentsOf: newZones)
                self.fetchBatchSparklines(for: newZones)
                if let info = resultInfo {
                    self.totalCount = info.totalCount
                    self.canLoadMore = info.page < info.totalPages
                    if self.canLoadMore { self.currentPage = info.page + 1 }
                } else {
                    self.canLoadMore = fetchedZones.count >= 50
                    if self.canLoadMore { self.currentPage += 1 }
                }
            } catch {
                // Visible retry row in the list; a silent error here looked like the
                // end of the list (truncated domains) or spun forever.
                self.loadMoreFailed = true
            }
        }
    }

    /// Search must cover the whole account, not just the pages already scrolled:
    /// pull every remaining page before the empty state can claim "no results".
    func loadAllZonesForSearch() async {
        while canLoadMore && !loadMoreFailed {
            await loadMoreZones()
        }
    }

    public func fetchBatchSparklines(for zones: [Zone]) {
        let activeZoneIds = zones.filter { $0.status.lowercased() == "active" }.map { $0.id }
        guard !activeZoneIds.isEmpty else { return }

        Task { [weak self] in
            guard let self = self else { return }
            var cachedMap: [String: ZoneSparklineCache] = [:]
            for id in activeZoneIds {
                let scopedKey = SWRCacheStore.accountScopedKey("zone_sparkline_\(id)")
                if let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: ZoneSparklineCache.self) {
                    cachedMap[id] = cached
                }
            }
            if !cachedMap.isEmpty {
                self.sparklines.merge(cachedMap) { _, new in new }
            }

            if let batchMap = try? await AnalyticsService.shared.getBatchZonesSparklines(zoneTags: activeZoneIds) {
                self.sparklines.merge(batchMap) { _, new in new }
                for (id, cache) in batchMap {
                    let scopedKey = SWRCacheStore.accountScopedKey("zone_sparkline_\(id)")
                    await SWRCacheStore.shared.setMemoryOnly(cache, forKey: scopedKey)
                }
            }
        }
    }

    @Published var isAddingZone: Bool = false
    @Published var addZoneError: String?

    func addZone(name: String) async -> Zone? {
        isAddingZone = true
        addZoneError = nil
        do {
            let accounts = try await zoneService.getAccounts()
            guard let targetAccount = CloudflareAccountSelection.resolve(accounts, storedId: CloudflareAccountSelection.storedAccountId()) else {
                addZoneError = String(localized: "No Cloudflare account found.")
                isAddingZone = false
                return nil
            }

            let zone = try await zoneService.createZone(name: name, accountId: targetAccount.id, jumpStart: false)
            NotificationCenter.default.post(name: .zoneCreated, object: nil, userInfo: ["zone": zone])
            await fetchZones(isRefresh: true)
            isAddingZone = false
            return zone
        } catch {
            addZoneError = APIError.formatCloudflareError(error.localizedDescription)
            isAddingZone = false
            return nil
        }
    }

    @Published var isDeleting: Bool = false

    func deleteZone(zoneId: String) async {
        isDeleting = true
        errorMessage = nil
        HapticManager.notification(.warning)
        do {
            _ = try await zoneService.deleteZone(zoneId: zoneId)
            RecentZonesManager.shared.removeZone(zoneId: zoneId)
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("zone_details_\(zoneId)"))
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("zone_sparkline_\(zoneId)"))

            // Remove locally
            if let index = zones.firstIndex(where: { $0.id == zoneId }) {
                zones.remove(at: index)
                totalCount = max(0, totalCount - 1)
                await SWRCacheStore.shared.set(zones, forKey: SWRCacheStore.accountScopedKey(zonesCacheKey))
            }
            NotificationCenter.default.post(name: .zoneDeleted, object: nil, userInfo: ["zoneId": zoneId])
            HapticManager.success()
            ToastManager.shared.showSuccess("Domain Deleted")
        } catch {
            // The row stays, so the failure must be visible here: the list error
            // state only shows when the list is empty.
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.error()
            ToastManager.shared.showError(raw: APIError.formatCloudflareError(error.localizedDescription))
        }
        isDeleting = false
    }

    private func syncFirstZoneToWidget(zones: [Zone]) {
        let topZoneId = RecentZonesManager.shared.recentZoneIds.first
        let targetZone = zones.first(where: { $0.id == topZoneId }) ?? zones.first
        guard let chosen = targetZone else { return }
        WidgetDataStore.shared.syncZoneWithAnalytics(zone: chosen)
    }
}

// MARK: - ZonePageInfoBox

/// Carries first-page pagination totals from the `@Sendable` fetcher to `onFresh`.
private final class ZonePageInfoBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTotalCount: Int?
    private var storedTotalPages: Int?

    var totalCount: Int? {
        lock.lock()
        defer { lock.unlock() }
        return storedTotalCount
    }

    var totalPages: Int? {
        lock.lock()
        defer { lock.unlock() }
        return storedTotalPages
    }

    func store(totalCount: Int?, totalPages: Int?) {
        lock.lock()
        defer { lock.unlock() }
        storedTotalCount = totalCount
        storedTotalPages = totalPages
    }
}
