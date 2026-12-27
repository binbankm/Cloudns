import Foundation

// MARK: - Bulk Redirects & Operations Models

public struct RedirectList: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let description: String?
    public let kind: String
    public let count: Int?
    public let createdOn: String?
    public let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description, kind, count
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }

    public init(
        id: String, name: String, description: String? = nil, kind: String = "redirect",
        count: Int? = nil, createdOn: String? = nil, modifiedOn: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.kind = kind
        self.count = count
        self.createdOn = createdOn
        self.modifiedOn = modifiedOn
    }
}

public struct RedirectListItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let redirect: RedirectItemDetail
    public let createdOn: String?
    public let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case id, redirect
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }

    public init(id: String, redirect: RedirectItemDetail, createdOn: String? = nil, modifiedOn: String? = nil) {
        self.id = id
        self.redirect = redirect
        self.createdOn = createdOn
        self.modifiedOn = modifiedOn
    }
}

public struct RedirectItemDetail: Codable, Equatable, Sendable {
    public let sourceUrl: String
    public let targetUrl: String
    public let statusCode: Int?
    public let preserveQueryString: Bool?
    public let includeSubdomains: Bool?
    public let subpathMatching: Bool?
    public let preservePathSuffix: Bool?

    enum CodingKeys: String, CodingKey {
        case sourceUrl = "source_url"
        case targetUrl = "target_url"
        case statusCode = "status_code"
        case preserveQueryString = "preserve_query_string"
        case includeSubdomains = "include_subdomains"
        case subpathMatching = "subpath_matching"
        case preservePathSuffix = "preserve_path_suffix"
    }

    public init(sourceUrl: String, targetUrl: String, statusCode: Int? = 301, preserveQueryString: Bool? = nil, includeSubdomains: Bool? = nil, subpathMatching: Bool? = nil, preservePathSuffix: Bool? = nil) {
        self.sourceUrl = sourceUrl
        self.targetUrl = targetUrl
        self.statusCode = statusCode
        self.preserveQueryString = preserveQueryString
        self.includeSubdomains = includeSubdomains
        self.subpathMatching = subpathMatching
        self.preservePathSuffix = preservePathSuffix
    }
}

public struct BulkOperationRef: Codable, Sendable {
    public let operationId: String
    enum CodingKeys: String, CodingKey {
        case operationId = "operation_id"
    }

    public init(operationId: String) {
        self.operationId = operationId
    }
}

// MARK: - Bulk Redirect Rules (account-level `http_request_redirect` phase)

// Docs: https://developers.cloudflare.com/rules/url-forwarding/bulk-redirects/create-api/

/// The account entry point ruleset of the `http_request_redirect` phase.
public struct BulkRedirectRuleset: Codable, Equatable, Sendable {
    public let id: String
    public let rules: [BulkRedirectRule]?
}

/// A rule that enables one Bulk Redirect List (`action: redirect` with `action_parameters.from_list`).
public struct BulkRedirectRule: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let expression: String?
    public let description: String?
    public let action: String?
    public let enabled: Bool?
    public let actionParameters: ActionParameters?

    public struct ActionParameters: Codable, Equatable, Sendable {
        public let fromList: FromList?

        enum CodingKeys: String, CodingKey {
            case fromList = "from_list"
        }
    }

    public struct FromList: Codable, Equatable, Sendable {
        public let name: String?
        public let key: String?
    }

    enum CodingKeys: String, CodingKey {
        case id, expression, description, action, enabled
        case actionParameters = "action_parameters"
    }

    /// Name of the list this rule enables, if it is a Bulk Redirect rule.
    public var listName: String? { actionParameters?.fromList?.name }

    /// Rules are enabled unless the API explicitly says otherwise.
    public var isEnabled: Bool { enabled ?? true }

    /// Request body for a rule that enables `listName`, exactly as in Cloudflare's documented example.
    static func payload(listName: String, enabled: Bool = true, description: String? = nil) -> [String: Any] {
        [
            "expression": "http.request.full_uri in $\(listName)",
            "description": description ?? "Bulk Redirect rule for \(listName)",
            "action": "redirect",
            "enabled": enabled,
            "action_parameters": [
                "from_list": [
                    "name": listName,
                    "key": "http.request.full_uri"
                ]
            ]
        ]
    }
}

/// How a Bulk Redirect List is wired into the account's redirect rules.
public enum BulkRedirectListStatus: Equatable, Sendable {
    case active(BulkRedirectRule)
    case disabled(BulkRedirectRule)
    case notEnabled
}
