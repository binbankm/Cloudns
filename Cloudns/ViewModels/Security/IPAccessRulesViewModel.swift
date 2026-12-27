import Combine
import Foundation
import SwiftUI

@MainActor
final class IPAccessRulesViewModel: BaseLoadableViewModel {
    @Published var rules: [IPAccessRule] = []
    @Published var isCreating: Bool = false

    private let accessRulesService: IPAccessRulesServiceProtocol

    init(accessRulesService: IPAccessRulesServiceProtocol = IPAccessRulesService.shared) {
        self.accessRulesService = accessRulesService
        super.init()
    }

    func fetchRules(zoneId: String) async {
        isLoading = true
        errorMessage = nil

        do {
            let (fetched, _) = try await accessRulesService.getIPAccessRules(zoneId: zoneId, page: 1, perPage: 50)
            self.rules = fetched
            self.hasFetchedData = true
        } catch {
            self.errorMessage = String(localized: "Failed to fetch access rules: \(error.localizedDescription)")
        }

        isLoading = false
    }

    func createRule(zoneId: String, mode: String, target: String, value: String, notes: String?) async -> Bool {
        isCreating = true
        defer { isCreating = false }

        do {
            let newRule = try await accessRulesService.createIPAccessRule(zoneId: zoneId, mode: mode, target: target, value: value, notes: notes)
            self.rules.insert(newRule, at: 0)
            return true
        } catch {
            self.errorMessage = String(localized: "Failed to create rule: \(error.localizedDescription)")
            return false
        }
    }

    func updateRule(zoneId: String, rule: IPAccessRule, mode: String, notes: String) async -> Bool {
        isCreating = true
        defer { isCreating = false }
        errorMessage = nil

        do {
            let updated = try await accessRulesService.updateIPAccessRule(zoneId: zoneId, rule: rule, mode: mode, notes: notes)
            if let index = rules.firstIndex(where: { $0.id == rule.id }) {
                rules[index] = updated
            }
            HapticManager.notification(.success)
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    func deleteRule(zoneId: String, ruleId: String) async {
        do {
            try await accessRulesService.deleteIPAccessRule(zoneId: zoneId, ruleId: ruleId)
            self.rules.removeAll { $0.id == ruleId }
            HapticManager.notification(.success)
        } catch {
            self.errorMessage = error.localizedDescription
            HapticManager.notification(.error)
        }
    }
}
