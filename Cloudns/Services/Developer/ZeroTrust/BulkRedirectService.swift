import Foundation

protocol BulkRedirectServiceProtocol: Sendable {
    func listRedirectLists(accountId: String) async throws -> [RedirectList]
    func createRedirectList(accountId: String, name: String, description: String?) async throws -> RedirectList
    func deleteRedirectList(accountId: String, listId: String) async throws
    func listRedirectListItems(accountId: String, listId: String) async throws -> [RedirectListItem]
    func createRedirectListItems(accountId: String, listId: String, items: [RedirectItemDetail]) async throws -> String
    func deleteRedirectListItems(accountId: String, listId: String, itemIds: [String]) async throws -> String
    func fetchRedirectRuleset(accountId: String) async throws -> BulkRedirectRuleset?
    func enableRedirectList(accountId: String, listName: String, rulesetId: String?) async throws -> BulkRedirectRuleset
    func setRedirectRuleEnabled(accountId: String, rulesetId: String, rule: BulkRedirectRule, enabled: Bool) async throws -> BulkRedirectRuleset
}

final class BulkRedirectService: BulkRedirectServiceProtocol {
    static let shared = BulkRedirectService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func listRedirectLists(accountId: String) async throws -> [RedirectList] {
        // Get lists has no pagination parameters; it returns every list.
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rules/lists")
        let (lists, _): ([RedirectList]?, ResultInfo?) = try await client.performRequest(request)
        guard let lists else { throw APIError.invalidResponse }
        return lists.filter { $0.kind == "redirect" }
    }

    func createRedirectList(accountId: String, name: String, description: String?) async throws -> RedirectList {
        var payload: [String: Any] = ["name": name, "kind": "redirect"]
        if let d = description { payload["description"] = d }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rules/lists", method: "POST", body: data)
        let (list, _): (RedirectList?, ResultInfo?) = try await client.performRequest(request)
        guard let l = list else { throw APIError.invalidResponse }
        return l
    }

    func deleteRedirectList(accountId: String, listId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rules/lists/\(listId)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func listRedirectListItems(accountId: String, listId: String) async throws -> [RedirectListItem] {
        try await PaginatedFetch.allCursorPages(
            path: "accounts/\(accountId)/rules/lists/\(listId)/items",
            queryItems: [URLQueryItem(name: "per_page", value: "500")]
        )
    }

    func createRedirectListItems(accountId: String, listId: String, items: [RedirectItemDetail]) async throws -> String {
        struct ItemWrapper: Codable { let redirect: RedirectItemDetail }
        let data = try JSONEncoder().encode(items.map { ItemWrapper(redirect: $0) })
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rules/lists/\(listId)/items", method: "POST", body: data)
        let (ref, _): (BulkOperationRef?, ResultInfo?) = try await client.performRequest(request)
        guard let op = ref?.operationId else { throw APIError.invalidResponse }
        return op
    }

    func deleteRedirectListItems(accountId: String, listId: String, itemIds: [String]) async throws -> String {
        struct ItemRef: Codable { let id: String }
        struct DeleteBody: Codable { let items: [ItemRef] }
        let data = try JSONEncoder().encode(DeleteBody(items: itemIds.map { ItemRef(id: $0) }))
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rules/lists/\(listId)/items", method: "DELETE", body: data)
        let (ref, _): (BulkOperationRef?, ResultInfo?) = try await client.performRequest(request)
        guard let op = ref?.operationId else { throw APIError.invalidResponse }
        return op
    }

    // MARK: - Bulk Redirect Rules

    // Lists only take effect once a rule in the account `http_request_redirect` entry point ruleset enables them.
    // Docs: https://developers.cloudflare.com/rules/url-forwarding/bulk-redirects/create-api/

    /// Returns `nil` only when the entry point ruleset does not exist yet (HTTP 404); other failures throw.
    func fetchRedirectRuleset(accountId: String) async throws -> BulkRedirectRuleset? {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rulesets/phases/http_request_redirect/entrypoint")
        let (data, httpResponse) = try await client.performRawRequest(request)
        if httpResponse.statusCode == 404 {
            return nil
        }
        if httpResponse.statusCode == 401 {
            throw APIError.httpError(data: data, statusCode: 401)
        }
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
        }
        let decoded: CloudflareResponse<BulkRedirectRuleset>
        do {
            decoded = try JSONDecoder().decode(CloudflareResponse<BulkRedirectRuleset>.self, from: data)
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
        guard decoded.success else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode)
        }
        return decoded.result
    }

    /// Adds a rule for `listName`. Appends to the existing entry point ruleset (other rules are untouched),
    /// or creates the entry point ruleset when the account has none yet.
    func enableRedirectList(accountId: String, listName: String, rulesetId: String?) async throws -> BulkRedirectRuleset {
        let rule = BulkRedirectRule.payload(listName: listName)
        let request: URLRequest
        if let rulesetId {
            let body = try JSONSerialization.data(withJSONObject: rule)
            request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rulesets/\(rulesetId)/rules", method: "POST", body: body)
        } else {
            let ruleset: [String: Any] = [
                "name": "default",
                "kind": "root",
                "phase": "http_request_redirect",
                "rules": [rule]
            ]
            let body = try JSONSerialization.data(withJSONObject: ruleset)
            request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rulesets", method: "POST", body: body)
        }
        return try await performRulesetRequest(request)
    }

    func setRedirectRuleEnabled(accountId: String, rulesetId: String, rule: BulkRedirectRule, enabled: Bool) async throws -> BulkRedirectRuleset {
        guard let listName = rule.listName else {
            throw APIError.cloudflareError(String(localized: "This rule does not reference a redirect list."))
        }
        var payload = BulkRedirectRule.payload(listName: listName, enabled: enabled, description: rule.description)
        if let expression = rule.expression {
            payload["expression"] = expression
        }
        if let key = rule.actionParameters?.fromList?.key {
            payload["action_parameters"] = ["from_list": ["name": listName, "key": key]]
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/rulesets/\(rulesetId)/rules/\(rule.id)", method: "PATCH", body: body)
        return try await performRulesetRequest(request)
    }

    private func performRulesetRequest(_ request: URLRequest) async throws -> BulkRedirectRuleset {
        let (ruleset, _): (BulkRedirectRuleset?, ResultInfo?) = try await client.performRequest(request)
        guard let ruleset else {
            throw APIError.cloudflareError(String(localized: "Cloudflare returned an empty ruleset."))
        }
        return ruleset
    }
}
