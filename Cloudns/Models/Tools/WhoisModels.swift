import Foundation

// MARK: - WHOIS Info Model

public struct WhoisInfo: Identifiable, Sendable {
    public nonisolated var id: String { domain }
    public let domain: String
    public let statuses: [String]
    public let registrar: String?
    /// Authoritative DNS provider, only for the DNS-delegation fallback (no RDAP record):
    /// shown as what it is, never dressed up as the registrar.
    public let dnsProvider: String?
    public let created: Date?
    public let updated: Date?
    public let expires: Date?
    public let nameservers: [String]

    public nonisolated init(
        domain: String,
        statuses: [String] = [],
        registrar: String? = nil,
        dnsProvider: String? = nil,
        created: Date? = nil,
        updated: Date? = nil,
        expires: Date? = nil,
        nameservers: [String] = []
    ) {
        self.domain = domain
        self.statuses = statuses
        self.registrar = registrar
        self.dnsProvider = dnsProvider
        self.created = created
        self.updated = updated
        self.expires = expires
        self.nameservers = nameservers
    }
}
