import Combine
import Foundation
import SwiftUI

/// Shared logic for screens that list the rules of one zone entry point ruleset
/// (WAF custom rules, rate limiting, transform, cache and single redirect rules).
///
/// API references (developers.cloudflare.com):
/// - Update a rule / reorder: ruleset-engine/rulesets-api/update-rule (PATCH .../rules/{rule_id}, `position`)
/// - Add a rule: ruleset-engine/rulesets-api/add-rule (POST .../rules)
/// - Delete a rule: ruleset-engine/rulesets-api/delete-rule
@MainActor
class RulesetPhaseViewModel: BaseLoadableViewModel {
    @Published var ruleset: Ruleset?
    @Published var rules: [WAFRule] = []
    /// True while a reorder request is in flight; used to disable further moves.
    @Published private(set) var isReordering = false

    let wafService: WAFRulesServiceProtocol
    /// Phase of the ruleset currently in `ruleset` / `rules`.
    private(set) var loadedPhase: String?
    private var cacheKey: String?

    init(wafService: WAFRulesServiceProtocol = WAFRulesService.shared) {
        self.wafService = wafService
        super.init()
    }

    // MARK: Loading

    func loadPhase(zoneId: String, phase: String, cacheKey: String? = nil) async {
        if loadedPhase != phase {
            ruleset = nil
            rules = []
        }
        self.cacheKey = cacheKey.map { SWRCacheStore.accountScopedKey($0) }
        if !hasFetchedData, let key = self.cacheKey,
           let cached = await SWRCacheStore.shared.get(forKey: key, as: [WAFRule].self), !cached.isEmpty {
            rules = cached
            hasFetchedData = true
        }
        await executeLoadingTask {
            let rs = try await self.wafService.fetchRulesetByPhase(zoneId: zoneId, phase: phase)
            self.loadedPhase = phase
            self.apply(rs)
        }
    }

    private func apply(_ updated: Ruleset?) {
        ruleset = updated
        rules = updated?.rules ?? []
        if let key = cacheKey {
            let snapshot = rules
            Task { await SWRCacheStore.shared.set(snapshot, forKey: key) }
        }
    }

    private func reload(zoneId: String) async {
        guard let phase = loadedPhase else { return }
        if let rs = try? await wafService.fetchRulesetByPhase(zoneId: zoneId, phase: phase) {
            apply(rs)
        }
    }

    // MARK: Enable / delete

    /// Flips `enabled` while sending back the rest of the rule unchanged. Returns whether it succeeded.
    @discardableResult
    func setEnabled(zoneId: String, rule: WAFRule, enabled: Bool) async -> Bool {
        guard let rs = ruleset else { return false }
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule.with(enabled: enabled)
        }
        do {
            let body = try RulePayloadBuilder.body(original: rule, edit: .toggling(rule, to: enabled))
            let updated = try await wafService.updateRule(zoneId: zoneId, rulesetId: rs.id, ruleId: rule.id, body: body)
            if let updated { apply(updated) }
            HapticManager.notification(.success)
            return true
        } catch {
            if let index = rules.firstIndex(where: { $0.id == rule.id }) {
                rules[index] = rule
            }
            reportActionError(error)
            HapticManager.notification(.error)
            return false
        }
    }

    @discardableResult
    func removeRule(zoneId: String, ruleId: String) async -> Bool {
        guard let rs = ruleset else {
            HapticManager.notification(.error)
            reportActionFailure(Self.staleItemMessage)
            return false
        }
        do {
            try await wafService.deleteWAFRule(zoneId: zoneId, rulesetId: rs.id, ruleId: ruleId)
            rules.removeAll { $0.id == ruleId }
            HapticManager.notification(.success)
            return true
        } catch {
            reportActionError(error)
            HapticManager.notification(.error)
            return false
        }
    }

    // MARK: Create / edit

    /// Adds a rule to `phase`. Appends to the loaded ruleset when it belongs to the same phase;
    /// otherwise `createRuleset` re-reads the entry point and appends or creates it.
    func saveNewRule(
        zoneId: String,
        phase: String,
        action: String,
        expression: String,
        description: String?,
        enabled: Bool,
        ratelimit: RateLimitConfig? = nil,
        actionParameters: ActionParameters? = nil
    ) async -> Bool {
        errorMessage = nil
        do {
            let updated: Ruleset
            if let rs = ruleset, loadedPhase == phase {
                updated = try await wafService.createWAFRule(
                    zoneId: zoneId, rulesetId: rs.id, action: action, expression: expression,
                    description: description, enabled: enabled, ratelimit: ratelimit, actionParameters: actionParameters
                )
            } else {
                updated = try await wafService.createRuleset(
                    zoneId: zoneId, phase: phase, action: action, expression: expression,
                    description: description, enabled: enabled, ratelimit: ratelimit, actionParameters: actionParameters
                )
            }
            if loadedPhase == nil || loadedPhase == phase {
                loadedPhase = phase
                apply(updated)
            }
            HapticManager.notification(.success)
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    /// Adds a rule built as raw JSON (Origin, Configuration, Compression and Custom Error rules).
    func saveNewRawRule(zoneId: String, phase: String, rule: Data) async -> Bool {
        errorMessage = nil
        do {
            let updated = try await wafService.createRawRule(zoneId: zoneId, phase: phase, rule: rule)
            if loadedPhase == nil || loadedPhase == phase {
                loadedPhase = phase
                apply(updated)
            }
            HapticManager.notification(.success)
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    /// PATCHes an existing rule with the full definition (original fields + edit).
    func saveEditedRule(zoneId: String, original: WAFRule, edit: RuleEdit) async -> Bool {
        errorMessage = nil
        guard let rs = ruleset else {
            errorMessage = String(localized: "The rule list is out of date. Pull to refresh and try again.")
            return false
        }
        do {
            let body = try RulePayloadBuilder.body(original: original, edit: edit)
            if let updated = try await wafService.updateRule(zoneId: zoneId, rulesetId: rs.id, ruleId: original.id, body: body) {
                apply(updated)
            } else {
                await reload(zoneId: zoneId)
            }
            HapticManager.notification(.success)
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    /// PATCHes a rule with a body built elsewhere (e.g. managed ruleset overrides).
    func saveRuleBody(zoneId: String, ruleId: String, body: Data) async -> Bool {
        errorMessage = nil
        guard let rs = ruleset else {
            errorMessage = String(localized: "The rule list is out of date. Pull to refresh and try again.")
            return false
        }
        do {
            if let updated = try await wafService.updateRule(zoneId: zoneId, rulesetId: rs.id, ruleId: ruleId, body: body) {
                apply(updated)
            } else {
                await reload(zoneId: zoneId)
            }
            HapticManager.notification(.success)
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    // MARK: Reorder

    func canMove(_ ruleId: String, by offset: Int) -> Bool {
        !isReordering && ruleset != nil && RuleOrdering.moving(ruleId, by: offset, in: rules.map(\.id)) != nil
    }

    /// `onMove` handler: one PATCH with `position` for the dragged rule.
    func moveRules(zoneId: String, from source: IndexSet, to destination: Int) async {
        guard source.count == 1, let sourceIndex = source.first, rules.indices.contains(sourceIndex) else { return }
        let ruleId = rules[sourceIndex].id
        let newOrder = RuleOrdering.applyingMove(rules.map(\.id), from: source, to: destination)
        await commitMove(zoneId: zoneId, ruleId: ruleId, newOrder: newOrder)
    }

    func moveRule(zoneId: String, ruleId: String, by offset: Int) async {
        guard let newOrder = RuleOrdering.moving(ruleId, by: offset, in: rules.map(\.id)) else { return }
        await commitMove(zoneId: zoneId, ruleId: ruleId, newOrder: newOrder)
    }

    private func commitMove(zoneId: String, ruleId: String, newOrder: [String]) async {
        guard let rs = ruleset, !isReordering, newOrder != rules.map(\.id),
              let position = RuleOrdering.position(for: ruleId, in: newOrder) else { return }
        let previous = rules
        let byId = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        rules = newOrder.compactMap { byId[$0] }
        isReordering = true
        defer { isReordering = false }
        do {
            if let updated = try await wafService.moveRule(zoneId: zoneId, rulesetId: rs.id, ruleId: ruleId, position: position) {
                apply(updated)
            } else {
                await reload(zoneId: zoneId)
            }
            HapticManager.notification(.success)
        } catch {
            rules = previous
            reportActionError(error)
            HapticManager.notification(.error)
            await reload(zoneId: zoneId)
        }
    }
}
