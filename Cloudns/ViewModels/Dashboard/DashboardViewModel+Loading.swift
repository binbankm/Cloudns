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
            // Hitting the page cap means counts/attention/chart cover only part of the
            // account; say so instead of presenting truncated numbers as complete.
            cardErrors[.zones] = totalPages > Self.zonePageLimit
                ? String(localized: "Some details could not be loaded")
                : nil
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
    static var zonePageLimit: Int { 100 }

    /// Loads the account-scoped cards in parallel; each card records its own success or error.
    func loadAccountCards(_ cards: [DashboardCard], generation: Int) async {
        guard let accountId = selectedAccount?.id, !accountId.isEmpty else {
            let message = String(localized: "Cloudns could not determine your Cloudflare account ID.")
            for card in cards { cardErrors[card] = message }
            if cards.contains(.compute) { pagesCheckFailed = true }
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
            // Only a successful Pages request proves no deployment failed; a failed one
            // leaves the attention check incomplete instead of reading as "All Good".
            if case .success? = pr {
                pagesCheckFinished = true
                pagesCheckFailed = false
            } else {
                pagesCheckFailed = true
            }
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

    /// Public status page, no credentials. A failure leaves the check unfinished (the card
    /// offers a retry) rather than letting an unreachable status page read as "All Good".
    func loadCloudflareIncidents(generation: Int) async {
        let summary = try? await CloudflareStatusService.shared.fetchCloudflareStatus()
        guard generation == loadGeneration else { return }
        guard let summary else {
            incidentsCheckFailed = true
            return
        }
        incidentsCheckFinished = true
        incidentsCheckFailed = false
        cloudflareIncidents = (summary.incidents ?? []).filter {
            DashboardAttention.openIncidentStates.contains($0.status.lowercased())
        }
    }

    /// Checks certificate packs of every active zone (bounded concurrency), throttled by
    /// `certificateCheckInterval` unless the user pulled to refresh. Any zone that fails to
    /// load leaves the check incomplete: partial coverage must not read as "All Good", and
    /// the throttle only starts after a fully successful pass.
    func loadCertificateAlerts(force: Bool, generation: Int) async {
        if !force, certificatesCheckFinished, let last = certificatesCheckedAt,
           Date().timeIntervalSince(last) < Self.certificateCheckInterval {
            return
        }
        let targets = zones.filter { $0.status.lowercased() == "active" }
        guard !targets.isEmpty else {
            guard generation == loadGeneration else { return }
            certificateAlerts = []
            certificatesCheckFinished = true
            certificatesCheckFailed = false
            return
        }
        let service = certificateService
        var alerts: [DashboardAttentionItem] = []
        var failedCount = 0
        var index = 0
        while index < targets.count {
            let chunk = Array(targets[index ..< min(index + Self.certificateCheckZoneLimit, targets.count)])
            index += chunk.count
            let results = await withTaskGroup(of: (DashboardAttentionItem?, Bool).self) { group in
                for zone in chunk {
                    group.addTask {
                        guard let packs = try? await service.getCertificates(zoneId: zone.id) else {
                            return (nil, true)
                        }
                        return (DashboardAttention.certificateAlert(zone: zone, packs: packs), false)
                    }
                }
                var collected: [(DashboardAttentionItem?, Bool)] = []
                for await item in group { collected.append(item) }
                return collected
            }
            guard generation == loadGeneration else { return }
            alerts.append(contentsOf: results.compactMap { $0.0 })
            failedCount += results.filter { $0.1 }.count
        }
        certificateAlerts = alerts.sorted { $0.title < $1.title }
        if failedCount == 0 {
            certificatesCheckedAt = Date()
            certificatesCheckFinished = true
            certificatesCheckFailed = false
        } else {
            certificatesCheckFailed = true
        }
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
