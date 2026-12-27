import Foundation

// MARK: - Turnstile Models

public struct TurnstileWidget: Codable, Identifiable, Equatable, Sendable {
    public var id: String { sitekey }
    public let sitekey: String
    public let name: String
    public let mode: String?
    public let domains: [String]?
    public let region: String?
    public let secret: String?
    public let createdOn: String?
    public let modifiedOn: String?

    enum CodingKeys: String, CodingKey {
        case sitekey, name, mode, domains, region, secret
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
    }

    public init(
        sitekey: String,
        name: String,
        mode: String? = nil,
        domains: [String]? = nil,
        region: String? = nil,
        secret: String? = nil,
        createdOn: String? = nil,
        modifiedOn: String? = nil
    ) {
        self.sitekey = sitekey
        self.name = name
        self.mode = mode
        self.domains = domains
        self.region = region
        self.secret = secret
        self.createdOn = createdOn
        self.modifiedOn = modifiedOn
    }
}

public struct TurnstileCreateInput: Codable, Sendable {
    public let name: String
    public let domains: [String]
    public let mode: String
    public let region: String?

    public init(name: String, domains: [String], mode: String = "managed", region: String? = "world") {
        self.name = name
        self.domains = domains
        self.mode = mode
        self.region = region
    }
}

public struct TurnstileUpdateInput: Codable, Sendable {
    public let name: String
    public let domains: [String]
    public let mode: String
    /// Sent back unchanged so an edit cannot reset the widget's region.
    public let region: String?

    public init(name: String, domains: [String], mode: String, region: String? = nil) {
        self.name = name
        self.domains = domains
        self.mode = mode
        self.region = region
    }
}
