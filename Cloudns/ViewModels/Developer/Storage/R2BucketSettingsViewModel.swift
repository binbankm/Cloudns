import Combine
import Foundation
import SwiftUI

enum R2SettingsSection: Hashable, Sendable {
    case managedDomain
    case customDomains
    case cors
}

@MainActor
final class R2BucketSettingsViewModel: BaseLoadableViewModel {
    let accountId: String
    let bucketName: String
    private let r2Service: R2ServiceProtocol

    @Published var managedDomain: R2ManagedDomain?
    @Published var customDomains: [R2CustomDomain] = []
    @Published var corsRules: [R2CORSRule] = []
    @Published var isManagedDomainEnabled: Bool = false
    @Published var lifecycleRules: [R2LifecycleRuleDraft] = []
    @Published var lifecycleError: String?

    init(accountId: String, bucketName: String, r2Service: R2ServiceProtocol = R2Service.shared) {
        self.accountId = accountId
        self.bucketName = bucketName
        self.r2Service = r2Service
        super.init()
    }

    /// Parts of the page whose request failed; their controls are disabled and say so.
    @Published var failedSections: Set<R2SettingsSection> = []

    func fetchSettings() async {
        await executeLoadingTask {
            let service = self.r2Service
            let account = self.accountId
            let bucket = self.bucketName
            // Separate requests: one failure (e.g. CORS) must not hide the others.
            async let fetchManaged = Result.catching { try await service.getR2ManagedDomain(accountId: account, bucketName: bucket) }
            async let fetchCustom = Result.catching { try await service.getR2CustomDomains(accountId: account, bucketName: bucket) }
            async let fetchCORS = Result.catching { try await service.getR2CORS(accountId: account, bucketName: bucket) }
            let (managed, custom, cors) = await (fetchManaged, fetchCustom, fetchCORS)

            if let error = managed.failure, custom.failure != nil, cors.failure != nil {
                throw error
            }
            await self.loadLifecycle()
            var failed: Set<R2SettingsSection> = []
            if let value = managed.value {
                self.managedDomain = value
                self.isManagedDomainEnabled = value.enabled ?? false
            } else {
                failed.insert(.managedDomain)
            }
            if let value = custom.value { self.customDomains = value } else { failed.insert(.customDomains) }
            if let value = cors.value { self.corsRules = value } else { failed.insert(.cors) }
            self.failedSections = failed
        }
    }

    func toggleManagedDomain(enabled: Bool) async {
        isManagedDomainEnabled = enabled
        do {
            try await r2Service.setR2ManagedDomain(accountId: accountId, bucketName: bucketName, enabled: enabled)
            HapticManager.impact(.light)
            await fetchSettings()
        } catch {
            isManagedDomainEnabled = !enabled
            reportActionError(error)
        }
    }

    func deleteCustomDomain(domain: String) async {
        do {
            try await r2Service.deleteR2CustomDomain(accountId: accountId, bucketName: bucketName, domain: domain)
            HapticManager.impact(.medium)
            await fetchSettings()
        } catch {
            reportActionError(error)
        }
    }

    func saveCORSRule(rule: R2CORSRule) async -> Bool {
        // Whole-set PUT: never start from the empty list a failed load left.
        guard hasFetchedData, !failedSections.contains(.cors) else { return false }
        var updated = corsRules
        updated.append(rule)
        do {
            try await r2Service.putR2CORS(accountId: accountId, bucketName: bucketName, rules: updated)
            HapticManager.impact(.medium)
            await fetchSettings()
            return true
        } catch {
            return false
        }
    }

    func deleteCORSRule(at index: Int) async {
        guard hasFetchedData, !failedSections.contains(.cors) else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        var updated = corsRules
        guard updated.indices.contains(index) else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        updated.remove(at: index)
        do {
            if updated.isEmpty {
                try await r2Service.deleteR2CORS(accountId: accountId, bucketName: bucketName)
            } else {
                try await r2Service.putR2CORS(accountId: accountId, bucketName: bucketName, rules: updated)
            }
            HapticManager.impact(.medium)
            await fetchSettings()
        } catch {
            reportActionError(error)
        }
    }

    // MARK: - Lifecycle rules (Phase 3b)

    /// Lifecycle failures are shown in their own section so CORS / domains still load.
    private func loadLifecycle() async {
        do {
            lifecycleRules = try await r2Service.getR2Lifecycle(accountId: accountId, bucketName: bucketName)
            lifecycleError = nil
        } catch {
            lifecycleError = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Saves `rule`, replacing the rule at `index` or appending. Returns nil on success.
    func saveLifecycleRule(_ rule: R2LifecycleRuleDraft, replacing index: Int?) async -> String? {
        // Whole-set PUT: a failed lifecycle load must not become an empty set.
        guard lifecycleError == nil else { return lifecycleError }
        if let index, !lifecycleRules.indices.contains(index) {
            return Self.staleItemMessage
        }
        var updated = lifecycleRules
        let trimmedId = rule.id.trimmingCharacters(in: .whitespaces)
        let duplicate = updated.enumerated().contains { $0.offset != index && $0.element.id == trimmedId }
        if duplicate {
            return String(localized: "A rule with this name already exists.")
        }
        if let index {
            updated[index] = rule
        } else {
            updated.append(rule)
        }
        do {
            try await r2Service.putR2Lifecycle(accountId: accountId, bucketName: bucketName, rules: updated)
            HapticManager.impact(.medium)
            await loadLifecycle()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    func deleteLifecycleRule(at index: Int) async {
        guard lifecycleError == nil else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        var updated = lifecycleRules
        guard updated.indices.contains(index) else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        updated.remove(at: index)
        do {
            try await r2Service.putR2Lifecycle(accountId: accountId, bucketName: bucketName, rules: updated)
            HapticManager.impact(.medium)
            await loadLifecycle()
        } catch {
            reportActionError(error)
        }
    }

    func toggleLifecycleRule(at index: Int, enabled: Bool) async {
        guard lifecycleRules.indices.contains(index) else {
            reportActionFailure(Self.staleItemMessage)
            return
        }
        var rule = lifecycleRules[index]
        rule.enabled = enabled
        if let message = await saveLifecycleRule(rule, replacing: index) {
            ToastManager.shared.showError(raw: message)
        }
    }

    // MARK: - Custom domains (Phase 3b)

    func attachCustomDomain(_ draft: R2CustomDomainDraft) async -> String? {
        do {
            try await r2Service.attachR2CustomDomain(accountId: accountId, bucketName: bucketName, draft: draft)
            HapticManager.impact(.medium)
            await fetchSettings()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    func updateCustomDomain(domain: String, enabled: Bool?, minTLS: String?) async -> String? {
        do {
            try await r2Service.updateR2CustomDomain(accountId: accountId, bucketName: bucketName, domain: domain, enabled: enabled, minTLS: minTLS)
            HapticManager.impact(.light)
            await fetchSettings()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Zones of this bucket's account, for the attach sheet's zone picker.
    /// Throws instead of returning a partial list as if it were complete.
    func loadAccountZones() async throws -> [Zone] {
        var all: [Zone] = []
        var page = 1
        while page <= 20 {
            let (zones, info) = try await ZoneService.shared.getZones(
                page: page, perPage: 50, name: nil, status: nil, accountId: accountId
            )
            all.append(contentsOf: zones)
            let totalPages = info?.totalPages ?? 1
            if page >= totalPages || zones.isEmpty { return all }
            page += 1
        }
        throw APIError.cloudflareError("This list has too many items to load completely. Narrow it down and try again.")
    }
}
