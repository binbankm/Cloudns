import Combine
import Foundation
import SwiftUI

@MainActor
final class GatewayRulesViewModel: BaseLoadableViewModel {
    let accountId: String
    private let gatewayService: GatewayServiceProtocol
    private let zoneService: ZoneServiceProtocol

    @Published var rules: [GatewayRule] = []
    @Published var searchText: String = ""

    init(
        accountId: String,
        gatewayService: GatewayServiceProtocol = GatewayService.shared,
        zoneService: ZoneServiceProtocol = ZoneService.shared
    ) {
        self.accountId = accountId
        self.gatewayService = gatewayService
        self.zoneService = zoneService
        super.init()
    }

    var filteredRules: [GatewayRule] {
        if searchText.isEmpty { return rules }
        return rules.filter { $0.name.localizedStandardContains(searchText) || ($0.action).localizedStandardContains(searchText) }
    }

    private func resolveTargetAccountId() async -> String {
        if !accountId.isEmpty { return accountId }
        return await CloudflareAccountSelection.resolveAccountId(using: zoneService)
    }

    func fetchRules() async {
        await executeLoadingTask {
            let targetId = await self.resolveTargetAccountId()
            guard !targetId.isEmpty else {
                self.rules = []
                return
            }
            self.rules = try await self.gatewayService.listGatewayRules(accountId: targetId)
        }
    }

    func createRule(
        name: String,
        action: String = "block",
        traffic: String,
        enabled: Bool = true,
        filters: [String] = ["dns"]
    ) async throws {
        let targetId = await resolveTargetAccountId()
        guard !targetId.isEmpty else { throw APIError.cloudflareError("Active account ID not found") }
        let newRule = try await gatewayService.createGatewayRule(
            accountId: targetId,
            name: name,
            action: action,
            traffic: traffic,
            enabled: enabled,
            filters: filters
        )
        withAnimation(DesignTokens.Motion.standard) {
            self.rules.insert(newRule, at: 0)
        }
        await fetchRules()
    }

    /// Saves an edited rule: PATCH when only name / description / status changed, otherwise a full PUT.
    func updateRule(_ rule: GatewayRule, name: String, description: String, enabled: Bool, action: String, traffic: String) async throws {
        let targetId = await resolveTargetAccountId()
        guard !targetId.isEmpty else { throw APIError.cloudflareError("Active account ID not found") }
        if GatewayRuleEdit.needsReplace(original: rule, action: action, traffic: traffic) {
            guard !traffic.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw APIError.cloudflareError("A traffic expression is required for this change.")
            }
            let current = try await gatewayService.getGatewayRuleRaw(accountId: targetId, ruleId: rule.id)
            let body = GatewayRuleEdit.replaceBody(
                current: current,
                name: name,
                description: description,
                enabled: enabled,
                action: action,
                traffic: traffic
            )
            try await gatewayService.replaceGatewayRule(accountId: targetId, ruleId: rule.id, body: try JSONSerialization.data(withJSONObject: body))
        } else {
            let body = GatewayRuleEdit.patchBody(name: name, description: description, enabled: enabled)
            try await gatewayService.patchGatewayRule(accountId: targetId, ruleId: rule.id, body: try JSONSerialization.data(withJSONObject: body))
        }
        await fetchRules()
    }

    func deleteRule(id: String) async {
        do {
            let targetId = await resolveTargetAccountId()
            guard !targetId.isEmpty else {
                reportActionFailure(Self.missingAccountMessage)
                return
            }
            try await ConfirmedRemoval.remove(from: self, \.rules, where: { $0.id == id }) {
                try await self.gatewayService.deleteGatewayRule(accountId: targetId, ruleId: id)
            }
            await fetchRules()
        } catch {
            reportActionError(error)
            await fetchRules()
        }
    }
}
