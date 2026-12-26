import Combine
import Foundation
import SwiftUI

/// WAF custom rules (`http_request_firewall_custom` entry point).
@MainActor
final class WAFViewModel: RulesetPhaseViewModel {
    static let phase = RulesetPhase.wafCustom

    func fetchWAFRules(zoneId: String) async {
        await loadPhase(zoneId: zoneId, phase: Self.phase, cacheKey: "waf_rules_\(zoneId)")
    }
}
