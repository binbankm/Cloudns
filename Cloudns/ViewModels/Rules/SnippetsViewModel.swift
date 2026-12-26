import Combine
import Foundation
import SwiftUI

@MainActor
final class SnippetsViewModel: BaseLoadableViewModel {
    @Published var snippets: [SnippetItem] = []
    @Published var rules: [WAFRule] = []
    @Published var rulesetId: String?

    private let snippetService: SnippetServiceProtocol

    init(snippetService: SnippetServiceProtocol = SnippetService.shared) {
        self.snippetService = snippetService
        super.init()
    }

    func fetchSnippets(zoneId: String) async {
        await executeLoadingTask {
            let service = self.snippetService
            async let fetchList = service.getSnippets(zoneId: zoneId)
            async let fetchRules = Result.catching { try await service.getSnippetRuleset(zoneId: zoneId) }
            let snips = try await fetchList
            let ruleset = await fetchRules
            self.snippets = snips
            switch ruleset {
            case .success(let value):
                self.rulesetId = value.0
                self.rules = value.1
            case .failure(let error):
                // Keep the snippets visible; the rules failing is reported as an action error.
                self.rules = []
                self.reportActionError(error)
            }
        }
    }

    func deleteSnippet(zoneId: String, snippetName: String) async -> Bool {
        do {
            try await snippetService.deleteSnippet(zoneId: zoneId, snippetName: snippetName)
            await fetchSnippets(zoneId: zoneId)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func saveSnippet(zoneId: String, name: String, code: String) async -> Bool {
        do {
            try await snippetService.putSnippet(zoneId: zoneId, name: name.trimmingCharacters(in: .whitespaces), code: code)
            await fetchSnippets(zoneId: zoneId)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func bindSnippetRule(zoneId: String, snippetName: String, expression: String, description: String?) async -> Bool {
        do {
            try await snippetService.bindSnippetRule(zoneId: zoneId, snippetName: snippetName, expression: expression, description: description)
            await fetchSnippets(zoneId: zoneId)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func deleteSnippetRule(zoneId: String, rulesetId: String, ruleId: String) async -> Bool {
        do {
            try await snippetService.deleteSnippetRule(zoneId: zoneId, rulesetId: rulesetId, ruleId: ruleId)
            await fetchSnippets(zoneId: zoneId)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func loadSnippetContent(zoneId: String, name: String) async -> String? {
        return try? await snippetService.getSnippetContent(zoneId: zoneId, name: name)
    }
}
