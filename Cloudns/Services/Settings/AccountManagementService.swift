import Foundation

/// Account-level management: Registrar domains, members and roles.
/// Endpoints and authorization checked against developers.cloudflare.com on 2026-12-24.
protocol AccountManagementServiceProtocol: Sendable {
    func listRegistrarDomains(accountId: String) async throws -> [RegistrarDomain]
    func updateRegistrarDomain(accountId: String, domain: String, body: JSONValue) async throws
    func listMembers(accountId: String) async throws -> [AccountMember]
    func listRoles(accountId: String) async throws -> [AccountRole]
    func inviteMember(accountId: String, body: JSONValue) async throws
    func updateMember(accountId: String, memberId: String, body: JSONValue) async throws
    func removeMember(accountId: String, memberId: String) async throws
}

final class AccountManagementService: AccountManagementServiceProtocol {
    static let shared = AccountManagementService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    // MARK: Registrar

    func listRegistrarDomains(accountId: String) async throws -> [RegistrarDomain] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/registrar/domains")
        let (raw, _): ([JSONValue]?, ResultInfo?) = try await client.performRequest(request)
        return (raw ?? []).compactMap(RegistrarDomain.init(json:))
    }

    /// PUT accounts/{account_id}/registrar/domains/{domain_name} — auto_renew / locked / privacy.
    func updateRegistrarDomain(accountId: String, domain: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/registrar/domains/\(domain)", method: "PUT", body: body)
    }

    // MARK: Members

    func listMembers(accountId: String) async throws -> [AccountMember] {
        let raw: [JSONValue] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/members", perPage: 50)
        return raw.compactMap(AccountMember.init(json:))
    }

    func listRoles(accountId: String) async throws -> [AccountRole] {
        let raw: [JSONValue] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/roles", perPage: 50)
        return raw.compactMap(AccountRole.init(json:)).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func inviteMember(accountId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/members", method: "POST", body: body)
    }

    func updateMember(accountId: String, memberId: String, body: JSONValue) async throws {
        try await send(path: "accounts/\(accountId)/members/\(memberId)", method: "PUT", body: body)
    }

    func removeMember(accountId: String, memberId: String) async throws {
        try await send(path: "accounts/\(accountId)/members/\(memberId)", method: "DELETE", body: nil)
    }

    // MARK: Helpers

    private func send(path: String, method: String, body: JSONValue?) async throws {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0.foundationObject) }
        let request = try factory.createAuthenticatedRequest(path: path, method: method, body: data)
        let (_, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
    }
}
