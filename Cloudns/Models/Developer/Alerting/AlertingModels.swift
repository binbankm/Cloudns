import Foundation

// MARK: - Alerting Models

public struct AlertingAvailableType: Codable, Identifiable, Equatable, Sendable {
    public var id: String { type }
    public let type: String
    public let displayName: String?
    public let description: String?
    /// "Format of additional configuration options (filters) for the alert type" (Alerting API models).
    public let filterOptions: [JSONValue]?

    enum CodingKeys: String, CodingKey {
        case type
        case displayName = "display_name"
        case description
        case filterOptions = "filter_options"
    }
}

public struct AlertingWebhookDestination: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String?
    public let url: String?
    /// Read-only, derived from the URL by Cloudflare (generic, slack, discord, …).
    public let type: String?
    public let createdAt: String?
    public let lastSuccess: String?
    public let lastFailure: String?

    enum CodingKeys: String, CodingKey {
        case id, name, url, type
        case createdAt = "created_at"
        case lastSuccess = "last_success"
        case lastFailure = "last_failure"
    }

    public init(
        id: String, name: String? = nil, url: String? = nil, type: String? = nil,
        createdAt: String? = nil, lastSuccess: String? = nil, lastFailure: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.type = type
        self.createdAt = createdAt
        self.lastSuccess = lastSuccess
        self.lastFailure = lastFailure
    }
}

public struct AlertingPolicy: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String?
    public let description: String?
    public let enabled: Bool?
    public let alertType: String?
    public let created: String?
    public let modified: String?
    public let alertInterval: String?
    /// `{ email: [{id}], webhooks: [{id}], pagerduty: [{id}] }` kept as returned, so edits never drop a destination type.
    public let mechanisms: JSONValue?
    public let filters: JSONValue?

    public var isEnabled: Bool {
        enabled ?? true
    }

    public var displayName: String {
        name ?? alertType ?? id
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, enabled
        case alertType = "alert_type"
        case created, modified
        case alertInterval = "alert_interval"
        case mechanisms, filters
    }

    public init(
        id: String,
        name: String?,
        description: String? = nil,
        enabled: Bool? = true,
        alertType: String? = nil,
        created: String? = nil,
        modified: String? = nil,
        alertInterval: String? = nil,
        mechanisms: JSONValue? = nil,
        filters: JSONValue? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.enabled = enabled
        self.alertType = alertType
        self.created = created
        self.modified = modified
        self.alertInterval = alertInterval
        self.mechanisms = mechanisms
        self.filters = filters
    }
}
