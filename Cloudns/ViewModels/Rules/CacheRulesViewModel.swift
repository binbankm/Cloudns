import Combine
import Foundation
import SwiftUI

/// Cache rules (`http_request_cache_settings` entry point).
@MainActor
final class CacheRulesViewModel: RulesetPhaseViewModel {
    static let phase = RulesetPhase.cacheSettings
    let zoneId: String

    init(zoneId: String, wafService: WAFRulesServiceProtocol = WAFRulesService.shared) {
        self.zoneId = zoneId
        super.init(wafService: wafService)
    }

    func fetchCacheRules() async {
        await loadPhase(zoneId: zoneId, phase: Self.phase)
    }
}
