import Foundation

/// Protocol defining Cloudflare Snippets domain service
protocol SnippetServiceProtocol: Sendable {
    func getSnippets(zoneId: String) async throws -> [SnippetItem]
    func getSnippetRuleset(zoneId: String) async throws -> (rulesetId: String?, rules: [WAFRule])
    func deleteSnippet(zoneId: String, snippetName: String) async throws
    func deleteSnippetRule(zoneId: String, rulesetId: String, ruleId: String) async throws
    func getSnippetContent(zoneId: String, name: String) async throws -> String
    func putSnippet(zoneId: String, name: String, code: String) async throws
    func bindSnippetRule(zoneId: String, snippetName: String, expression: String, description: String?) async throws
}

/// Concrete domain service for Cloudflare Snippets
final class SnippetService: SnippetServiceProtocol {
    static let shared = SnippetService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getSnippets(zoneId: String) async throws -> [SnippetItem] {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets")
        let (snips, _): ([SnippetItem]?, ResultInfo?) = try await client.performRequest(request)
        return snips ?? []
    }

    /// Placeholder "ruleset id" returned to the UI; snippet rules live in their own endpoint.
    static let snippetRulesId = "snippet_rules"

    func getSnippetRuleset(zoneId: String) async throws -> (rulesetId: String?, rules: [WAFRule]) {
        let rules = try await fetchSnippetRules(zoneId: zoneId)
        let mapped = rules.map { rule in
            WAFRule(
                id: rule.stableId,
                action: "run_snippet",
                expression: rule.expression,
                description: rule.description,
                enabled: rule.enabled ?? true,
                ratelimit: nil,
                action_parameters: ActionParameters(snippet_name: rule.snippetName)
            )
        }
        return (Self.snippetRulesId, mapped)
    }

    /// `GET /zones/{zone_id}/snippets/snippet_rules`
    func fetchSnippetRules(zoneId: String) async throws -> [SnippetRule] {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets/snippet_rules")
        do {
            let (rules, _): ([SnippetRule]?, ResultInfo?) = try await client.performRequest(request)
            return rules ?? []
        } catch where APIError.hasCloudflareCode(error, in: Self.noEntrypointCodes) {
            // Zones that never had a snippet rule answer 404 "could not find entrypoint ruleset". That is an empty list.
            return []
        }
    }

    /// 10003: no entrypoint ruleset in the `http_request_snippets` phase yet (live account, 2026-12-25).
    static let noEntrypointCodes: Set<Int> = [10003]

    /// `PUT /zones/{zone_id}/snippets/snippet_rules` replaces the whole list; an empty list uses `DELETE`.
    private func replaceSnippetRules(zoneId: String, rules: [SnippetRule]) async throws {
        if rules.isEmpty {
            let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets/snippet_rules", method: "DELETE")
            let (_, _): ([SnippetRule]?, ResultInfo?) = try await client.performRequest(request)
            return
        }
        let payload = SnippetRulesInput(rules: rules.map {
            SnippetRuleInput(snippet_name: $0.snippetName, expression: $0.expression, description: $0.description ?? "", enabled: $0.enabled ?? true)
        })
        let data = try JSONEncoder().encode(payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets/snippet_rules", method: "PUT", body: data)
        let (_, _): ([SnippetRule]?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteSnippet(zoneId: String, snippetName: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets/\(snippetName)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteSnippetRule(zoneId: String, rulesetId: String, ruleId: String) async throws {
        // Re-read the current list (a failed read throws, so existing rules are never wiped by accident).
        let current = try await fetchSnippetRules(zoneId: zoneId)
        let remaining = current.filter { $0.stableId != ruleId }
        guard remaining.count < current.count else {
            throw APIError.cloudflareError(String(localized: "The rule no longer exists. Please refresh and try again."))
        }
        try await replaceSnippetRules(zoneId: zoneId, rules: remaining)
    }

    func getSnippetContent(zoneId: String, name: String) async throws -> String {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/snippets/\(name)/content", contentType: "")
        let data = try await client.performDataRequest(request)
        return String(data: data, encoding: .utf8) ?? ""
    }

    func putSnippet(zoneId: String, name: String, code: String) async throws {
        // multipart requires both `metadata` ({"main_module": <file>}) and `files`; the names must match.
        let boundary = "Boundary-\(UUID().uuidString)"
        let fileName = "\(name).js"
        let metadata = try JSONSerialization.data(withJSONObject: ["main_module": fileName])
        let body = MultipartFormData.encode(parts: [
            MultipartPart(name: "metadata", filename: nil, contentType: "application/json", data: metadata),
            MultipartPart(name: "files", filename: fileName, contentType: "application/javascript+module", data: Data(code.utf8))
        ], boundary: boundary)

        let request = try factory.createAuthenticatedRequest(
            path: "zones/\(zoneId)/snippets/\(name)",
            method: "PUT",
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        struct Res: Codable { let snippet_name: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func bindSnippetRule(zoneId: String, snippetName: String, expression: String, description: String?) async throws {
        // PUT replaces the whole list, so append to the rules that currently exist.
        // If reading fails the error is thrown and nothing is written.
        var rules = try await fetchSnippetRules(zoneId: zoneId)
        rules.append(SnippetRule(
            snippetName: snippetName,
            expression: expression,
            description: description ?? "Snippet \(snippetName)",
            enabled: true
        ))
        try await replaceSnippetRules(zoneId: zoneId, rules: rules)
    }
}
