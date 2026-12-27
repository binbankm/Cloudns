import Foundation

// MARK: - Models for Cloudflare Statuspage

public struct CFStatusSummary: Codable, Equatable, Sendable {
    public let page: CFStatusPage?
    public let status: CFOverallStatus?
    public let components: [CFComponentItem]?
    public let incidents: [CFIncidentItem]?
    public let scheduledMaintenances: [CFIncidentItem]?

    enum CodingKeys: String, CodingKey {
        case page, status, components, incidents
        case scheduledMaintenances = "scheduled_maintenances"
    }

    public init(
        page: CFStatusPage? = nil,
        status: CFOverallStatus? = nil,
        components: [CFComponentItem]? = nil,
        incidents: [CFIncidentItem]? = nil,
        scheduledMaintenances: [CFIncidentItem]? = nil
    ) {
        self.page = page
        self.status = status
        self.components = components
        self.incidents = incidents
        self.scheduledMaintenances = scheduledMaintenances
    }
}

public struct CFStatusPage: Codable, Equatable, Sendable {
    public let id: String?
    public let name: String?
    public let url: String?
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, url
        case updatedAt = "updated_at"
    }

    public init(id: String? = nil, name: String? = nil, url: String? = nil, updatedAt: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.updatedAt = updatedAt
    }
}

public struct CFOverallStatus: Codable, Equatable, Sendable {
    public let indicator: String // none, minor, major, critical
    public let description: String

    public init(indicator: String, description: String) {
        self.indicator = indicator
        self.description = description
    }
}

public struct CFComponentItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let status: String // operational, degraded_performance, partial_outage, major_outage
    public let description: String?
    public let position: Int?
    /// Statuspage group headers are components too; their status merely mirrors
    /// their children, so counting them double-counts every issue.
    public let group: Bool?

    public init(
        id: String,
        name: String,
        status: String,
        description: String? = nil,
        position: Int? = nil,
        group: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.description = description
        self.position = position
        self.group = group
    }
}

public struct CFIncidentItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let status: String // resolved, monitoring, identified, investigating
    public let impact: String // none, minor, major, critical
    public let createdAt: String?
    public let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, status, impact
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(id: String, name: String, status: String, impact: String, createdAt: String? = nil, updatedAt: String? = nil) {
        self.id = id
        self.name = name
        self.status = status
        self.impact = impact
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
