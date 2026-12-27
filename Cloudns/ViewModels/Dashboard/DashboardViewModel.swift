import Combine
import Foundation
import SwiftUI

@MainActor
final class DashboardViewModel: BaseLoadableViewModel {
    let zoneService: ZoneServiceProtocol
    let workerService: WorkerServiceProtocol
    let pagesService: PagesServiceProtocol
    let tunnelService: TunnelServiceProtocol
    let kvService: KVServiceProtocol
    let r2Service: R2ServiceProtocol
    let d1Service: D1ServiceProtocol
    let dashboardService: DashboardServiceProtocol
    let certificateService: CertificateServiceProtocol = CertificateService.shared

    @Published var accounts: [Account] = []
    @Published var selectedAccount: Account?

    @Published var zones: [Zone] = []
    @Published var workers: [WorkerScript] = []
    @Published var pages: [PagesProject] = []
    @Published var tunnels: [CFTunnel] = []

    @Published var kvCount: Int = 0
    @Published var r2Count: Int = 0
    @Published var d1Count: Int = 0
    /// Open Cloudflare incidents from the public status page; empty when it cannot be reached.
    @Published var cloudflareIncidents: [CFIncidentItem] = []

    /// Zones whose certificate packs expired, timed out or expire soon.
    @Published var certificateAlerts: [DashboardAttentionItem] = []
    var certificatesCheckedAt: Date?
    /// Certificates change slowly; re-check at most this often to keep request volume low.
    static let certificateCheckInterval: TimeInterval = 6 * 3600
    /// Zones checked concurrently per chunk (one request each); every active zone is covered.
    static let certificateCheckZoneLimit = 30

    @Published var sparklines: [String: ZoneSparklineCache] = [:]
    @Published var recentZones: [Zone] = []

    // MARK: - Global Fleet Trend Analytics

    @Published var fleetMetrics: [FleetHourlyMetric] = []
    @Published var selectedChartMetric: DashboardChartMetric = .requests
    @Published var isFetchingFleetAnalytics: Bool = false
    /// True once a fleet analytics request finished (or there was nothing to ask for),
    /// so an empty chart can show "no data" instead of loading forever.
    @Published var fleetAnalyticsSettled: Bool = false
    /// The last fleet analytics request failed; with no metrics the card offers a retry
    /// instead of claiming there is no traffic.
    @Published var fleetAnalyticsFailed: Bool = false

    /// Bumped whenever a newer load (or an account switch) supersedes the running one, so a
    /// slow request from the previous account can never overwrite the current account's data.
    var loadGeneration = 0
    /// Attention sources that finished a check at least once for the current account. Only then
    /// may an empty list be shown as "All Good" (a cached snapshot alone proves nothing).
    var incidentsCheckFinished = false
    var certificatesCheckFinished = false
    var pagesCheckFinished = false
    /// A check that failed (or could not cover every zone) must never read as "All Good":
    /// the card shows a retry row instead until a later pass succeeds.
    var incidentsCheckFailed = false
    var certificatesCheckFailed = false
    var pagesCheckFailed = false
    /// Sparkline throttle: the recent list reappears often, its 24 h data does not change as fast.
    var lastSparklineFetchAt: Date?
    var lastSparklineZoneIds: [String] = []

    private var cancellables = Set<AnyCancellable>()

    init(
        zoneService: ZoneServiceProtocol = ZoneService.shared,
        workerService: WorkerServiceProtocol = WorkerService.shared,
        pagesService: PagesServiceProtocol = PagesService.shared,
        tunnelService: TunnelServiceProtocol = TunnelService.shared,
        kvService: KVServiceProtocol = KVService.shared,
        r2Service: R2ServiceProtocol = R2Service.shared,
        d1Service: D1ServiceProtocol = D1Service.shared,
        dashboardService: DashboardServiceProtocol = DashboardService.shared
    ) {
        self.zoneService = zoneService
        self.workerService = workerService
        self.pagesService = pagesService
        self.tunnelService = tunnelService
        self.kvService = kvService
        self.r2Service = r2Service
        self.d1Service = d1Service
        self.dashboardService = dashboardService
        super.init()

        NotificationCenter.default.publisher(for: .recentZonesDidUpdate)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshRecentZones()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .zoneUpdated)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { [weak self] in
                    await self?.fetchDashboard(isRefresh: true)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .zoneCreated)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { [weak self] in
                    await self?.fetchDashboard(isRefresh: true)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .developerResourceMutated)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { [weak self] in
                    await self?.fetchDashboard(isRefresh: true)
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .zoneDeleted)
            .receive(on: RunLoop.main)
            .sink { [weak self] notif in
                guard let self = self else { return }
                if let deletedId = notif.userInfo?["zoneId"] as? String {
                    self.zones.removeAll { $0.id == deletedId }
                    self.recentZones.removeAll { $0.id == deletedId }
                    self.sparklines.removeValue(forKey: deletedId)
                    self.certificateAlerts.removeAll { $0.targetId == deletedId }
                    self.refreshRecentZones()
                    self.shareAttentionWithWidget()
                } else {
                    Task { [weak self] in
                        await self?.fetchDashboard(isRefresh: true)
                    }
                }
            }
            .store(in: &cancellables)
    }

    public func refreshRecentZones() {
        self.recentZones = RecentZonesManager.shared.getRecentZones(from: self.zones, limit: 3)
        self.fetchRecentSparklines()
        self.syncTopZoneToWidget()
    }

    var activeZonesCount: Int {
        zones.filter { $0.status.lowercased() == "active" }.count
    }

    var healthyTunnelsCount: Int {
        tunnels.filter { $0.isHealthy }.count
    }

    var totalStorageCount: Int {
        kvCount + r2Count + d1Count
    }

    func resetState() {
        loadGeneration += 1
        zones = []
        workers = []
        pages = []
        tunnels = []
        kvCount = 0
        r2Count = 0
        d1Count = 0
        cloudflareIncidents = []
        certificateAlerts = []
        certificatesCheckedAt = nil
        incidentsCheckFinished = false
        certificatesCheckFinished = false
        pagesCheckFinished = false
        incidentsCheckFailed = false
        certificatesCheckFailed = false
        pagesCheckFailed = false
        sparklines = [:]
        recentZones = []
        lastSparklineFetchAt = nil
        lastSparklineZoneIds = []
        fleetMetrics = []
        isFetchingFleetAnalytics = false
        fleetAnalyticsSettled = false
        fleetAnalyticsFailed = false
        accounts = []
        selectedAccount = nil
        cardErrors = [:]
        loadedCards = []
        retryingCards = []
        resetLoadingState()
    }

    /// Drops everything that belongs to the previously selected Cloudflare account (same login),
    /// keeping the account list itself so the switcher stays usable while reloading.
    func clearAccountScopedState() {
        loadGeneration += 1
        zones = []
        workers = []
        pages = []
        tunnels = []
        kvCount = 0
        r2Count = 0
        d1Count = 0
        certificateAlerts = []
        certificatesCheckedAt = nil
        incidentsCheckFinished = false
        certificatesCheckFinished = false
        pagesCheckFinished = false
        incidentsCheckFailed = false
        certificatesCheckFailed = false
        pagesCheckFailed = false
        sparklines = [:]
        recentZones = []
        lastSparklineFetchAt = nil
        lastSparklineZoneIds = []
        fleetMetrics = []
        isFetchingFleetAnalytics = false
        fleetAnalyticsSettled = false
        fleetAnalyticsFailed = false
        cardErrors = [:]
        loadedCards = []
        retryingCards = []
    }

    // MARK: - Per-card state

    /// Error text per card. A card with an error shows it with a retry instead of a count.
    @Published var cardErrors: [DashboardCard: String] = [:]
    /// Cards whose numbers came from a successful request or the cached snapshot.
    @Published var loadedCards: Set<DashboardCard> = []
    @Published var retryingCards: Set<DashboardCard> = []

    var showsAccountSwitcher: Bool {
        CloudflareAccountSelection.showsSwitcher(for: accounts)
    }

    /// Switches to another Cloudflare account under the same login and reloads account data.
    func selectAccount(_ account: Account) {
        guard account.id != selectedAccount?.id else { return }
        selectedAccount = account
        CloudflareAccountSelection.select(account)
    }

    /// Applies a selection made elsewhere (notification) and reloads everything account-scoped,
    /// including the attention sources and the traffic chart of the new account.
    func handleAccountChanged() async {
        clearAccountScopedState()
        let generation = loadGeneration
        // Resolve from the stored choice, not the previous selection: the account list may not
        // be loaded yet, and a failed list request must not keep the old account's ID.
        let storedId = CloudflareAccountSelection.storedAccountId()
        let knownAccount = accounts.first { $0.id == storedId }
        selectedAccount = nil
        await resolveSelectedAccount(generation: generation)
        guard generation == loadGeneration else { return }
        if selectedAccount == nil, let storedId {
            selectedAccount = knownAccount ?? Account(id: storedId, name: String(localized: "Cloudflare Account"))
        }
        // Widgets follow the selected account: drop the old account's snapshots, then reload
        // the zones (now filtered by account) and the account cards, which write new snapshots.
        WidgetDataStore.shared.clearCloudflareAccountSnapshots()
        await loadZonesCard(generation: generation)
        await loadAccountCards(DashboardCard.accountScoped, generation: generation)
        await persistSnapshot(generation: generation)
        await loadCloudflareIncidents(generation: generation)
        await loadCertificateAlerts(force: true, generation: generation)
        guard generation == loadGeneration else { return }
        shareAttentionWithWidget()
    }

    /// Re-runs only the requests behind one card, plus the attention sources that read from it.
    func retry(_ card: DashboardCard) async {
        guard !retryingCards.contains(card) else { return }
        retryingCards.insert(card)
        defer { retryingCards.remove(card) }
        let generation = loadGeneration
        switch card {
        case .zones:
            await loadZonesCard(generation: generation)
            await loadCloudflareIncidents(generation: generation)
            await loadCertificateAlerts(force: true, generation: generation)
        case .compute, .storage, .tunnels:
            if selectedAccount == nil { await resolveSelectedAccount(generation: generation) }
            await loadAccountCards([card], generation: generation)
        }
        await persistSnapshot(generation: generation)
        guard generation == loadGeneration else { return }
        shareAttentionWithWidget()
    }

    var snapshotKey: String {
        let accountSuffix = CloudflareAccountSelection.storedAccountId().map { "_\($0)" } ?? ""
        return SWRCacheStore.accountScopedKey("dashboard_overview_snapshot\(accountSuffix)")
    }

    func fetchDashboard(isRefresh: Bool = false) async {
        loadGeneration += 1
        let generation = loadGeneration
        let scopedKey = snapshotKey

        if !hasFetchedData, let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: DashboardSnapshot.self) {
            guard generation == loadGeneration else { return }
            zones = cached.zones
            workers = cached.workers
            pages = cached.pages
            tunnels = cached.tunnels
            kvCount = cached.kvCount
            r2Count = cached.r2Count
            d1Count = cached.d1Count
            loadedCards = Set(DashboardCard.allCases)
            hasFetchedData = true
            refreshRecentZones()
            syncTopWorkerToWidget()
            syncTopPagesToWidget()

            let chartKey = SWRCacheStore.accountScopedKey("dashboard_fleet_metrics")
            if let cachedMetrics = await SWRCacheStore.shared.get(forKey: chartKey, as: [FleetHourlyMetric].self),
               !cachedMetrics.isEmpty, generation == loadGeneration {
                fleetMetrics = cachedMetrics
            }
        }

        await executeLoadingTask(clearError: isRefresh) {
            await self.resolveSelectedAccount(generation: generation)
            await self.loadZonesCard(generation: generation)
            await self.loadAccountCards(DashboardCard.accountScoped, generation: generation)
            await self.persistSnapshot(generation: generation)
            await self.loadCloudflareIncidents(generation: generation)
            await self.loadCertificateAlerts(force: isRefresh, generation: generation)
            guard generation == self.loadGeneration else { return }
            self.shareAttentionWithWidget()
        }
    }

    /// Saves the snapshot only when every card loaded, so a failed card is never cached as 0.
    func persistSnapshot(generation: Int) async {
        guard generation == loadGeneration else { return }
        syncTopZoneToWidget()
        syncTopWorkerToWidget()
        syncTopPagesToWidget()
        if loadedCards.contains(.zones) {
            fetchFleetAnalytics(generation: generation)
        } else {
            fleetAnalyticsSettled = true
        }
        guard loadedCards.isSuperset(of: Set(DashboardCard.allCases)), cardErrors.isEmpty else { return }
        let snapshot = DashboardSnapshot(
            zones: zones,
            workers: workers,
            pages: pages,
            tunnels: tunnels,
            kvCount: kvCount,
            r2Count: r2Count,
            d1Count: d1Count
        )
        await SWRCacheStore.shared.set(snapshot, forKey: snapshotKey)
    }
}
