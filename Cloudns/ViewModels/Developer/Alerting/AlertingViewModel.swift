import Combine
import Foundation
import SwiftUI

@MainActor
final class AlertingViewModel: BaseLoadableViewModel {
    let accountId: String
    private let alertingService: AlertingServiceProtocol

    @Published var availableTypes: [AlertingAvailableType] = []
    @Published var policies: [AlertingPolicy] = []
    @Published var webhooks: [AlertingWebhookDestination] = []

    init(accountId: String, alertingService: AlertingServiceProtocol = AlertingService.shared) {
        self.accountId = accountId
        self.alertingService = alertingService
        super.init()
    }

    func fetchData() async {
        await executeLoadingTask {
            let service = self.alertingService
            let accountId = self.accountId
            async let fetchTypes = Result.catching { try await service.listAvailableAlertTypes(accountId: accountId) }
            async let fetchHooks = Result.catching { try await service.listAlertingWebhooks(accountId: accountId) }
            // Policies are the main content: a failure is shown instead of an empty list.
            let pols = try await service.listAlertingPolicies(accountId: accountId)
            let (types, hooks) = await (fetchTypes, fetchHooks)
            // Auxiliary failures keep the last known values instead of
            // presenting "no types / no webhooks" as fact.
            if let types = types.value { self.availableTypes = types }
            self.policies = pols
            if let hooks = hooks.value { self.webhooks = hooks }
        }
    }

    func deletePolicy(id: String) async {
        do {
            try await alertingService.deleteAlertingPolicy(accountId: accountId, policyId: id)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }

    // MARK: - Create / edit

    /// Error shown in the editor sheet.
    @Published var editorError: String?

    func alertType(for type: String) -> AlertingAvailableType? {
        availableTypes.first { $0.type == type }
    }

    /// Creates (`policyId == nil`) or replaces a policy. Returns whether it succeeded.
    func savePolicy(_ draft: AlertingPolicyDraft, policyId: String?) async -> Bool {
        editorError = nil
        if let problem = draft.validationError {
            editorError = problem
            return false
        }
        do {
            let body = try draft.body()
            if let policyId {
                try await alertingService.updateAlertingPolicy(accountId: accountId, policyId: policyId, body: body)
            } else {
                try await alertingService.createAlertingPolicy(accountId: accountId, body: body)
            }
            HapticManager.notification(.success)
            await fetchData()
            return true
        } catch {
            editorError = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    /// Turns a policy on or off by sending its full definition back with `enabled` changed.
    func setEnabled(_ policy: AlertingPolicy, enabled: Bool) async {
        var draft = AlertingPolicyDraft(policy: policy)
        draft.enabled = enabled
        do {
            try await alertingService.updateAlertingPolicy(accountId: accountId, policyId: policy.id, body: try draft.body())
            HapticManager.notification(.success)
            await fetchData()
        } catch {
            reportActionError(error)
            HapticManager.notification(.error)
        }
    }
}

extension AlertingViewModel {
    /// Creates or renames a webhook destination. Returns whether it succeeded.
    func saveWebhook(_ draft: AlertingWebhookDraft) async -> Bool {
        editorError = nil
        if let problem = draft.validationError {
            editorError = problem
            return false
        }
        do {
            let body = try draft.body()
            if let webhookId = draft.webhookId {
                try await alertingService.updateAlertingWebhook(
                    accountId: accountId, webhookId: webhookId, body: body
                )
            } else {
                try await alertingService.createAlertingWebhook(accountId: accountId, body: body)
            }
            HapticManager.notification(.success)
            await fetchData()
            return true
        } catch {
            editorError = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    func deleteWebhook(id: String) async {
        do {
            try await alertingService.deleteAlertingWebhook(accountId: accountId, webhookId: id)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }
}
