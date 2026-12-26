import Combine
import Foundation
import SwiftUI

@MainActor
final class LoadBalancerViewModel: BaseLoadableViewModel {
    let zoneId: String
    private let lbService: LoadBalancerServiceProtocol
    private let zoneService: ZoneServiceProtocol

    @Published var loadBalancers: [LoadBalancer] = []
    @Published var pools: [LBPool] = []
    @Published var monitors: [LBMonitor] = []

    private var cachedAccountId: String?

    init(
        zoneId: String,
        lbService: LoadBalancerServiceProtocol = LoadBalancerService.shared,
        zoneService: ZoneServiceProtocol = ZoneService.shared
    ) {
        self.zoneId = zoneId
        self.lbService = lbService
        self.zoneService = zoneService
        super.init()
    }

    private func resolveAccountId() async throws -> String {
        if let aid = cachedAccountId, !aid.isEmpty {
            return aid
        }
        let zone = try await self.zoneService.getZoneDetails(zoneId: self.zoneId)
        let aid = zone.account?.id ?? ""
        self.cachedAccountId = aid
        return aid
    }

    func fetchData() async {
        await executeLoadingTask {
            let accountId = try await self.resolveAccountId()

            async let fetchLBs = self.lbService.getLoadBalancers(zoneId: self.zoneId)
            async let fetchPools = self.lbService.getLBPools(accountId: accountId)
            async let fetchMonitors = self.lbService.getLBMonitors(accountId: accountId)

            let (newLBs, newPools, newMonitors) = try await (fetchLBs, fetchPools, fetchMonitors)
            self.loadBalancers = newLBs
            self.pools = newPools
            self.monitors = newMonitors
        }
    }

    func createLoadBalancer(payload: LoadBalancerUpdate) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            _ = try await lbService.createLoadBalancer(zoneId: zoneId, lb: payload)
            await fetchData()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteLoadBalancer(id: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await lbService.deleteLoadBalancer(zoneId: zoneId, lbId: id)
            await fetchData()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createPool(payload: LBPoolUpdate) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let accountId = try await resolveAccountId()
            _ = try await lbService.createLBPool(accountId: accountId, pool: payload)
            await fetchData()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deletePool(poolId: String) async {
        do {
            let accountId = try await resolveAccountId()
            try await lbService.deleteLBPool(accountId: accountId, poolId: poolId)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }

    func createMonitor(payload: LBMonitorUpdate) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let accountId = try await resolveAccountId()
            _ = try await lbService.createLBMonitor(accountId: accountId, monitor: payload)
            await fetchData()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteMonitor(monitorId: String) async {
        do {
            let accountId = try await resolveAccountId()
            try await lbService.deleteLBMonitor(accountId: accountId, monitorId: monitorId)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }

    // MARK: - Edit (PATCH)

    func updateLoadBalancer(id: String, payload: LoadBalancerUpdate) async -> Bool {
        await runEdit { _ in _ = try await self.lbService.updateLoadBalancer(zoneId: self.zoneId, lbId: id, lb: payload) }
    }

    func updatePool(poolId: String, payload: LBPoolUpdate) async -> Bool {
        await runEdit { accountId in _ = try await self.lbService.updateLBPool(accountId: accountId, poolId: poolId, pool: payload) }
    }

    func updateMonitor(monitorId: String, payload: LBMonitorUpdate) async -> Bool {
        await runEdit { accountId in _ = try await self.lbService.updateLBMonitor(accountId: accountId, monitorId: monitorId, monitor: payload) }
    }

    func setLoadBalancerEnabled(_ lb: LoadBalancer, enabled: Bool) async {
        _ = await updateLoadBalancer(id: lb.id, payload: LoadBalancerUpdate(enabled: enabled))
    }

    private func runEdit(_ work: @escaping (String) async throws -> Void) async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let accountId = try await resolveAccountId()
            try await work(accountId)
            await fetchData()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
