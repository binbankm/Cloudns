import Foundation

// MARK: - Loading

/// Requests behind the dashboard cards. Each card records its own success or error, so one failed
/// request never zeroes the others. Every loader takes the `loadGeneration` it belongs to and
/// drops its results when a newer load (or an account switch) has superseded it.
extension DashboardViewModel {
    func resolveSelectedAccount(generation: Int) async {
        do {
            let fetchedAccounts = try await zoneService.getAccounts()
            guard generation == loadGeneration else { return }
            accounts = fetchedAccounts
            // An empty list means the key cannot list accounts (or lost access): clear the stale
            // selection so the zones fallback below can still find the account.
            selectedAccount = CloudflareAccountSelection.resolve(
                fetchedAccounts,
                storedId: CloudflareAccountSelection.storedAccountId()
            )
        } catch is CancellationError {
            return
        } catch {
            // Keep the previous selection; the zones fallback below may still find an account.
        }
    }

    /// Loads every zone page (50 per page, capped) so the counts, the attention list and the
    /// traffic chart are not silently limited to the first page on larger accounts.
    func loadZonesCard(generation: Int) async {
        do {
            let accountFilter = CloudflareAccountSelection.filterAccountId(for: accounts, storedId: selectedAccount?.id)
            var fetchedZones: [Zone] = []
            var page = 1
            var totalPages = 1
            while page <= totalPages, page <= Self.zonePageLimit {
                let (pageZones, info) = try await zoneService.getZones(
                    page: page, perPage: 50, name: nil, status: nil, accountId: accountFilter
                )
                guard generation == loadGeneration else { return }
                fetchedZones.append(contentsOf: pageZones)
                totalPages = max(info?.totalPages ?? 1, 1)
                page += 1
            }
            // Pages can overlap when zones change mid-load; keep the first copy of each zone.
            var seenIds = Set<String>()
            zones = fetchedZones.filter { seenIds.insert($0.id).inserted }
            WidgetDataStore.shared.saveZoneDirectory(zones)
            loadedCards.insert(.zones)
            cardErrors[.zones] = nil
            refreshRecentZones()
            if selectedAccount == nil, let zoneAccount = zones.first?.account {
                selectedAccount = Account(
                    id: zoneAccount.id,
                    name: zoneAccount.name ?? String(localized: "Cloudflare Account")
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == loadGeneration else { return }
            cardErrors[.zones] = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Upper bound of zone pages per load (50 zones each).
    static var zonePageLimit: Int { 20 }

    /// Loads the account-scoped cards in parallel; each card records its own success or error.
    func loadAccountCards(_ cards: [DashboardCard], generation: Int) async {
        guard let accountId = selectedAccount?.id, !accountId.isEmpty else {
            let message = String(localized: "Cloudns could not determine your Cloudflare account ID.")
            for card in cards { cardErrors[card] = message }
            if cards.contains(.compute) { pagesCheckFinished = true }
            return
        }
        let ws = workerService, ps = pagesService, ts = tunnelService
        let ks = kvService, rs = r2Service, ds = d1Service
        let wantsCompute = cards.contains(.compute)
        let wantsStorage = cards.contains(.storage)
        let wantsTunnels = cards.contains(.tunnels)

        async let workerList = Self.attempt(if: wantsCompute) { try await ws.getWorkers(accountId: accountId) }
        async let pagesList = Self.attempt(if: wantsCompute) { try await ps.getPagesProjects(accountId: accountId) }
        async let t = Self.attempt(if: wantsTunnels) { try await ts.getTunnels(accountId: accountId) }
        async let k = Self.attempt(if: wantsStorage) { try await ks.getKVNamespaces(accountId: accountId).count }
        async let r = Self.attempt(if: wantsStorage) { try await rs.getR2Buckets(accountId: accountId).count }
        async let databaseCount = Self.attempt(if: wantsStorage) { try await ds.getD1Databases(accountId: accountId).count }
        let (wr, pr, tr, kr, rr, dr) = await (workerList, pagesList, t, k, r, databaseCount)

        // A switch made while the requests were running wins; drop the stale results.
        guard generation == loadGeneration, selectedAccount?.id == accountId else { return }

        if wantsCompute, !Self.isCancelled(wr), !Self.isCancelled(pr) {
            if case .success(let value)? = wr { workers = value }
            if case .success(let value)? = pr { pages = value }
            pagesCheckFinished = true
            record(.compute, results: [wr?.failureMessage, pr?.failureMessage])
        }
        if wantsTunnels, !Self.isCancelled(tr) {
            // Deleted tunnels can linger in the list response; they are not resources any more.
            if case .success(let value)? = tr { tunnels = value.filter { $0.deletedAt == nil } }
            record(.tunnels, results: [tr?.failureMessage])
        }
        if wantsStorage, !Self.isCancelled(kr), !Self.isCancelled(rr), !Self.isCancelled(dr) {
            if case .success(let value)? = kr { kvCount = value }
            if case .success(let value)? = rr { r2Count = value }
            if case .success(let value)? = dr { d1Count = value }
            record(.storage, results: [kr?.failureMessage, rr?.failureMessage, dr?.failureMessage])
        }
    }

    /// Public status page, no credentials. A failure only hides the incident rows, but the check
    /// still counts as finished so "All Good" is not blocked forever by an unreachable status page.
    func loadCloudflareIncidents(generation: Int) async {
        let summary = try? await CloudflareStatusService.shared.fetchCloudflareStatus()
        guard generation == loadGeneration else { return }
        incidentsCheckFinished = true
        guard let summary else { return }
        cloudflareIncidents = (summary.incidents ?? []).filter {
            DashboardAttention.openIncidentStates.contains($0.status.lowercased())
        }
    }

    /// Checks certificate packs of active zones, throttled by `certificateCheckInterval`
    /// unless the user pulled to refresh. A zone that fails to load is skipped.
    func loadCertificateAlerts(force: Bool, generation: Int) async {
        if !force, let last = certificatesCheckedAt, Date().timeIntervalSince(last) < Self.certificateCheckInterval {
            return
        }
        let targets = Array(zones.filter { $0.status.lowercased() == "active" }.prefix(Self.certificateCheckZoneLimit))
        guard !targets.isEmpty else {
            guard generation == loadGeneration else { return }
            certificateAlerts = []
            certificatesCheckFinished = true
            return
        }
        let service = certificateService
        let alerts = await withTaskGroup(of: DashboardAttentionItem?.self) { group -> [DashboardAttentionItem] in
            for zone in targets {
                group.addTask {
                    guard let packs = try? await service.getCertificates(zoneId: zone.id) else { return nil }
                    return DashboardAttention.certificateAlert(zone: zone, packs: packs)
                }
            }
            var collected: [DashboardAttentionItem] = []
            for await item in group {
                if let item { collected.append(item) }
            }
            return collected
        }
        guard generation == loadGeneration else { return }
        certificateAlerts = alerts.sorted { $0.title < $1.title }
        certificatesCheckedAt = Date()
        certificatesCheckFinished = true
    }

    func record(_ card: DashboardCard, results: [String?]) {
        if let message = DashboardCardOutcome.firstError(results) {
            cardErrors[card] = message
        } else {
            cardErrors[card] = nil
            loadedCards.insert(card)
        }
    }

    /// True when the request was cancelled: its card keeps the previous state instead of
    /// recording a success with stale or zero values.
    nonisolated static func isCancelled<T>(_ result: Result<T, Error>?) -> Bool {
        guard case .failure(let error)? = result else { return false }
        return error is CancellationError
    }

    /// Runs `operation` only when `enabled`; `nil` means the card was not requested.
    nonisolated static func attempt<T: Sendable>(
        if enabled: Bool,
        _ operation: @Sendable () async throws -> T
    ) async -> Result<T, Error>? {
        guard enabled else { return nil }
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }
}
