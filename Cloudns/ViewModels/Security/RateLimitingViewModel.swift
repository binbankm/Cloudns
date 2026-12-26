import Combine
import Foundation
import SwiftUI

/// Rate limiting rules (`http_ratelimit` entry point).
@MainActor
final class RateLimitingViewModel: RulesetPhaseViewModel {
    static let phase = RulesetPhase.rateLimit

    func fetchRateLimitingRules(zoneId: String) async {
        await loadPhase(zoneId: zoneId, phase: Self.phase)
    }
}
