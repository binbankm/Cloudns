import Combine
import SwiftUI

// MARK: - RegistrarDomainsViewModel

@MainActor
final class RegistrarDomainsViewModel: BaseLoadableViewModel {
    let accountId: String
    @Published var domains: [RegistrarDomain] = []
    @Published var updatingDomain: String?

    private let service: AccountManagementServiceProtocol
    private var loadGeneration = 0

    init(accountId: String, service: AccountManagementServiceProtocol = AccountManagementService.shared) {
        self.accountId = accountId
        self.service = service
        super.init()
    }

    func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        await executeLoadingTask {
            let loaded = try await self.service.listRegistrarDomains(accountId: self.accountId)
                .sorted { $0.name < $1.name }
            guard generation == self.loadGeneration else { return }
            self.domains = loaded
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
            // The change was accepted, but if the reload failed the toggle still
            // shows the old value; reporting success would invite toggling it back.
            return errorMessage == nil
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
    private var loadGeneration = 0

    init(accountId: String, service: AccountManagementServiceProtocol = AccountManagementService.shared) {
        self.accountId = accountId
        self.service = service
        super.init()
    }

    func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        await executeLoadingTask {
            let loaded = try await self.service.listMembers(accountId: self.accountId)
                .sorted { $0.email.localizedStandardCompare($1.email) == .orderedAscending }
            guard generation == self.loadGeneration else { return }
            self.members = loaded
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
        // A selected role the loaded catalog no longer contains would be silently
        // dropped from the PUT, removing access the user meant to keep.
        guard roleIds.isSubset(of: Set(roles.map(\.id))) else {
            return BaseLoadableViewModel.staleItemMessage
        }
        guard let body = AccountMemberPayload.rolesBody(selected: roleIds, available: roles) else {
            return String(localized: "Choose at least one role.")
        }
        return await perform { try await self.service.updateMember(accountId: self.accountId, memberId: member.id, body: body) }
    }

    func remove(member: AccountMember) async -> String? {
        await perform { try await self.service.removeMember(accountId: self.accountId, memberId: member.id) }
    }

    private func perform(_ action: () async throws -> Void) async -> String? {
        // Swipe-to-remove is not disabled while a save runs; a second action must
        // not race the first one's reload.
        guard !isSaving else { return BaseLoadableViewModel.staleItemMessage }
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
