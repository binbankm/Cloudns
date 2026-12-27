import Combine
import Foundation
import SwiftUI

/// Deployed WAF managed rulesets (`http_request_firewall_managed` entry point): execute rules,
/// their on/off state and ruleset-level overrides.
@MainActor
final class ManagedWAFViewModel: RulesetPhaseViewModel {
    static let phase = RulesetPhase.wafManaged

    /// Managed ruleset ID → name, from `GET zones/{zone_id}/rulesets`.
    @Published var rulesetNames: [String: String] = [:]

    var executeRules: [WAFRule] {
        rules.filter { $0.action == "execute" }
    }

    /// Skip rules in the same phase (WAF exceptions); shown as a count only.
    var exceptionCount: Int {
        rules.filter { $0.action == "skip" }.count
    }

    func fetch(zoneId: String) async {
        await loadPhase(zoneId: zoneId, phase: Self.phase, cacheKey: "waf_managed_\(zoneId)")
        if let summaries = try? await wafService.listZoneRulesets(zoneId: zoneId) {
            rulesetNames = ManagedWAFViewModel.names(from: summaries)
        }
    }

    func displayName(for rule: WAFRule) -> String {
        let deployment = ManagedRulesetOverrides.deployment(of: rule)
        if let id = deployment.rulesetId, let name = rulesetNames[id] { return name }
        if let description = rule.description?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty {
            return description
        }
        return deployment.rulesetId ?? String(localized: "Managed Ruleset")
    }

    func saveOverrides(zoneId: String, rule: WAFRule, action: String?, rulesetEnabled: Bool?) async -> Bool {
        do {
            let body = try ManagedRulesetOverrides.body(original: rule, action: action, rulesetEnabled: rulesetEnabled)
            return await saveRuleBody(zoneId: zoneId, ruleId: rule.id, body: body)
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            return false
        }
    }

    nonisolated static func names(from summaries: [RulesetSummary]) -> [String: String] {
        var result: [String: String] = [:]
        for summary in summaries {
            if let name = summary.name, !name.isEmpty, result[summary.id] == nil {
                result[summary.id] = name
            }
        }
        return result
    }
}
