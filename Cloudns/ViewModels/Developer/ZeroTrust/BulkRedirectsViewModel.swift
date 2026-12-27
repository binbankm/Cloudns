import Combine
import Foundation
import SwiftUI

@MainActor
final class BulkRedirectsViewModel: BaseLoadableViewModel {
    let accountId: String
    private let bulkRedirectService: BulkRedirectServiceProtocol

    @Published var lists: [RedirectList] = []
    /// Account `http_request_redirect` entry point ruleset; nil when it does not exist yet.
    @Published var redirectRuleset: BulkRedirectRuleset?
    /// Set when the rule status could not be read, so the UI does not claim lists are inactive.
    @Published var rulesErrorMessage: String?
    @Published var busyListNames: Set<String> = []

    init(accountId: String, bulkRedirectService: BulkRedirectServiceProtocol = BulkRedirectService.shared) {
        self.accountId = accountId
        self.bulkRedirectService = bulkRedirectService
        super.init()
    }

    func fetchLists() async {
        await executeLoadingTask {
            self.lists = try await self.bulkRedirectService.listRedirectLists(accountId: self.accountId)
        }
        await fetchRules()
    }

    func fetchRules() async {
        do {
            redirectRuleset = try await bulkRedirectService.fetchRedirectRuleset(accountId: accountId)
            rulesErrorMessage = nil
        } catch {
            rulesErrorMessage = error.localizedDescription
        }
    }

    /// Status of a list, or nil while the rule state is unknown (load failed).
    func status(for list: RedirectList) -> BulkRedirectListStatus? {
        guard rulesErrorMessage == nil else { return nil }
        let rules = (redirectRuleset?.rules ?? []).filter { $0.listName == list.name }
        if let active = rules.first(where: { $0.isEnabled }) {
            return .active(active)
        }
        if let disabled = rules.first {
            return .disabled(disabled)
        }
        return .notEnabled
    }

    /// Lists that no rule references, i.e. whose redirects are not applied.
    var inactiveListCount: Int {
        lists.filter { list in
            if case .active = status(for: list) { return false }
            return status(for: list) != nil
        }.count
    }

    func enable(_ list: RedirectList) async -> Bool {
        guard !busyListNames.contains(list.name) else { return false }
        busyListNames.insert(list.name)
        defer { busyListNames.remove(list.name) }
        do {
            switch status(for: list) {
            case .disabled(let rule):
                guard let rulesetId = redirectRuleset?.id else { return false }
                redirectRuleset = try await bulkRedirectService.setRedirectRuleEnabled(accountId: accountId, rulesetId: rulesetId, rule: rule, enabled: true)
            case .notEnabled:
                redirectRuleset = try await bulkRedirectService.enableRedirectList(accountId: accountId, listName: list.name, rulesetId: redirectRuleset?.id)
            case .active:
                return true
            case .none:
                // Rule state unknown (load failed): do not claim success or
                // add a duplicate rule on top of an unseen one.
                return false
            }
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func disable(_ list: RedirectList) async -> Bool {
        guard !busyListNames.contains(list.name) else { return false }
        guard case .active(let rule) = status(for: list), let rulesetId = redirectRuleset?.id else { return false }
        busyListNames.insert(list.name)
        defer { busyListNames.remove(list.name) }
        do {
            redirectRuleset = try await bulkRedirectService.setRedirectRuleEnabled(accountId: accountId, rulesetId: rulesetId, rule: rule, enabled: false)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func createList(name: String, description: String?) async -> Bool {
        do {
            _ = try await bulkRedirectService.createRedirectList(accountId: accountId, name: name, description: description)
            await fetchLists()
            return true
        } catch {
            return false
        }
    }

    func deleteList(id: String) async {
        do {
            try await bulkRedirectService.deleteRedirectList(accountId: accountId, listId: id)
            await fetchLists()
        } catch {
            reportActionError(error)
        }
    }
}
