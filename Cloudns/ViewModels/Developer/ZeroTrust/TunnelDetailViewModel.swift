import Combine
import Foundation
import SwiftUI

@MainActor
final class TunnelDetailViewModel: BaseLoadableViewModel {
    let accountId: String
    let tunnel: CFTunnel
    private let tunnelService: TunnelServiceProtocol

    @Published var ingressRules: [TunnelIngressRule] = []
    @Published var token: String?
    @Published var connectors: [TunnelConnector] = []
    @Published var connectorsError: String?
    @Published var isDeleting = false
    /// Ingress is replaced as a whole set; never write from the empty
    /// state a failed configuration load leaves behind.
    private var hasLoadedConfiguration = false

    init(accountId: String, tunnel: CFTunnel, tunnelService: TunnelServiceProtocol = TunnelService.shared) {
        self.accountId = accountId
        self.tunnel = tunnel
        self.tunnelService = tunnelService
        super.init()
    }

    func fetchConfiguration() async {
        await executeLoadingTask {
            async let fetchConfig = self.tunnelService.getTunnelConfigurations(accountId: self.accountId, tunnelId: self.tunnel.id)
            async let fetchTok = self.tunnelService.getTunnelToken(accountId: self.accountId, tunnelId: self.tunnel.id)
            let (rules, tok) = try await (fetchConfig, fetchTok)
            self.ingressRules = rules
            self.hasLoadedConfiguration = true
            self.token = tok
        }
        await fetchConnectors()
    }

    /// Connector status is loaded separately so a failure here does not hide the ingress configuration.
    func fetchConnectors() async {
        do {
            connectors = try await tunnelService.getTunnelConnectors(accountId: accountId, tunnelId: tunnel.id)
            connectorsError = nil
        } catch {
            connectorsError = error.localizedDescription
        }
    }

    /// Edge connections that are actively serving traffic, across all connectors.
    var activeConnectionCount: Int {
        connectors.reduce(0) { total, connector in
            total + (connector.conns ?? []).filter { $0.isPendingReconnect != true }.count
        }
    }

    func addIngressRule(hostname: String, path: String?, service: String) async -> Bool {
        guard hasLoadedConfiguration else { return false }
        var updated = ingressRules
        let newRule = TunnelIngressRule(hostname: hostname.isEmpty ? nil : hostname, path: path?.isEmpty == true ? nil : path, service: service)
        if let last = updated.last, last.hostname == nil && last.path == nil {
            updated.insert(newRule, at: updated.count - 1)
        } else {
            updated.append(newRule)
            if !updated.contains(where: { $0.hostname == nil && $0.path == nil }) {
                updated.append(TunnelIngressRule(hostname: nil, path: nil, service: "http_status:404"))
            }
        }

        do {
            try await tunnelService.updateTunnelConfigurations(accountId: accountId, tunnelId: tunnel.id, ingressRules: updated)
            self.ingressRules = updated
            return true
        } catch {
            return false
        }
    }

    func deleteIngressRule(at index: Int) async {
        guard hasLoadedConfiguration else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        var updated = ingressRules
        guard updated.indices.contains(index) else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        updated.remove(at: index)
        if updated.isEmpty || !updated.contains(where: { $0.hostname == nil && $0.path == nil }) {
            updated.append(TunnelIngressRule(hostname: nil, path: nil, service: "http_status:404"))
        }
        do {
            try await tunnelService.updateTunnelConfigurations(accountId: accountId, tunnelId: tunnel.id, ingressRules: updated)
            self.ingressRules = updated
        } catch {
            reportActionError(error)
        }
    }

    func deleteTunnel() async -> Bool {
        isDeleting = true
        do {
            try await tunnelService.deleteTunnel(accountId: accountId, tunnelId: tunnel.id)
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("dashboard_overview_snapshot"))
            NotificationCenter.default.post(name: .developerResourceMutated, object: nil)
            isDeleting = false
            return true
        } catch {
            isDeleting = false
            return false
        }
    }
}
