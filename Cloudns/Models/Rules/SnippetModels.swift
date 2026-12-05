import Foundation

// MARK: - Snippets Models

public struct SnippetItem: Codable, Identifiable, Equatable, Sendable {
    public var id: String { snippet_name }
    public let snippet_name: String
    public let modifiedOn: String?
    public let createdOn: String?
    
    enum CodingKeys: String, CodingKey {
        case snippet_name
        case modifiedOn = "modified_on"
        case createdOn = "created_on"
    }
    
    public init(snippet_name: String, modifiedOn: String? = nil, createdOn: String? = nil) {
        self.snippet_name = snippet_name
        self.modifiedOn = modifiedOn
        self.createdOn = createdOn
    }
    
}

// MARK: - Snippet Rules (`/zones/{zone_id}/snippets/snippet_rules`)

/// A rule that decides which requests execute a snippet.
public struct SnippetRule: Codable, Identifiable, Equatable, Sendable {
    public let id: String?
    public let snippetName: String
    public let expression: String
    public let description: String?
    public let enabled: Bool?
    public let lastUpdated: String?
    
    public var stableId: String { id ?? "\(snippetName)|\(expression)" }
    
    enum CodingKeys: String, CodingKey {
        case id
        case snippetName = "snippet_name"
        case expression
        case description
        case enabled
        case lastUpdated = "last_updated"
    }
    
    public init(id: String? = nil, snippetName: String, expression: String, description: String? = nil, enabled: Bool? = true, lastUpdated: String? = nil) {
        self.id = id
        self.snippetName = snippetName
        self.expression = expression
        self.description = description
        self.enabled = enabled
        self.lastUpdated = lastUpdated
    }
}

/// Write payload for `PUT .../snippets/snippet_rules` (read-only fields omitted).
struct SnippetRuleInput: Codable, Sendable {
    let snippet_name: String
    let expression: String
    let description: String
    let enabled: Bool
}

struct SnippetRulesInput: Codable, Sendable {
    let rules: [SnippetRuleInput]
}
