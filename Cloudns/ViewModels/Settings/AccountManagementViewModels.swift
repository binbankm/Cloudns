import Combine
import SwiftUI

// MARK: - RegistrarDomainsViewModel

@MainActor
final class RegistrarDomainsViewModel: BaseLoadableViewModel {
    let accountId: String
    @Published var domains: [RegistrarDomain] = []
    @Published var updatingDomain: String?

    private let service: AccountManagementServiceProtocol

    init(accountId: String, service: AccountManagementServiceProtocol = AccountManagementService.shared) {
        self.accountId = accountId
        self.service = service
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            self.domains = try await self.service.listRegistrarDomains(accountId: self.accountId)
                .sorted { $0.name < $1.name }
        }
    }

    func domain(named name: String) -> RegistrarDomain? {
        domains.first { $0.name == name }
    }

    func update(domain: String, setting: RegistrarDomainSetting, value: Bool) async -> Bool {
        updatingDomain = domain
        defer { updatingDomain = nil }
        do {
            try await service.updateRegistrarDomain(accountId: accountId, domain: domain, body: setting.body(value))
            await load()
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }
}

// MARK: - AccountMembersViewModel

@MainActor
final class AccountMembersViewModel: BaseLoadableViewModel {
    let accountId: String
    @Published var members: [AccountMember] = []
    @Published var roles: [AccountRole] = []
    @Published var hasLoadedRoles = false
    @Published var rolesError: String?
    @Published var isSaving = false

    private let service: AccountManagementServiceProtocol

    init(accountId: String, service: AccountManagementServiceProtocol = AccountManagementService.shared) {
        self.accountId = accountId
        self.service = service
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            self.members = try await self.service.listMembers(accountId: self.accountId)
                .sorted { $0.email.localizedStandardCompare($1.email) == .orderedAscending }
        }
        if roles.isEmpty { await loadRoles() }
    }

    func loadRoles() async {
        do {
            roles = try await service.listRoles(accountId: accountId)
            rolesError = nil
        } catch {
            rolesError = APIError.formatCloudflareError(error.localizedDescription)
        }
        hasLoadedRoles = true
    }

    /// Returns an error message, or nil on success.
    func invite(email: String, roleIds: Set<String>) async -> String? {
        guard let body = AccountMemberPayload.inviteBody(email: email, roleIds: Array(roleIds)) else {
            return String(localized: "Enter a valid e-mail address and choose at least one role.")
        }
        return await perform { try await self.service.inviteMember(accountId: self.accountId, body: body) }
    }

    func updateRoles(member: AccountMember, roleIds: Set<String>) async -> String? {
        guard let body = AccountMemberPayload.rolesBody(selected: roleIds, available: roles) else {
            return String(localized: "Choose at least one role.")
        }
        return await perform { try await self.service.updateMember(accountId: self.accountId, memberId: member.id, body: body) }
    }

    func remove(member: AccountMember) async -> String? {
        await perform { try await self.service.removeMember(accountId: self.accountId, memberId: member.id) }
    }

    private func perform(_ action: () async throws -> Void) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            try await action()
            await load()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}
