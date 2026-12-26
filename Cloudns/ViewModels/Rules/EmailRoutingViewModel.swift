import Combine
import Foundation
import SwiftUI

@MainActor
final class EmailRoutingViewModel: BaseLoadableViewModel {
    let zoneId: String
    private let emailService: EmailRoutingServiceProtocol
    private let zoneService: ZoneServiceProtocol

    @Published var settings: EmailRoutingSettings?
    @Published var rules: [EmailRoutingRule] = []
    @Published var destinations: [EmailDestinationAddress] = []
    @Published var catchAllRule: EmailRoutingRule?
    @Published var accountId: String?

    var verifiedDestinations: [EmailDestinationAddress] {
        destinations.filter { $0.isVerified }
    }

    init(
        zoneId: String,
        emailService: EmailRoutingServiceProtocol = EmailRoutingService.shared,
        zoneService: ZoneServiceProtocol = ZoneService.shared
    ) {
        self.zoneId = zoneId
        self.emailService = emailService
        self.zoneService = zoneService
        super.init()
    }

    func fetchData() async {
        await executeLoadingTask {
            let zone = try await self.zoneService.getZoneDetails(zoneId: self.zoneId)
            let accId = zone.account?.id ?? ""
            self.accountId = accId

            async let fetchSettings = self.emailService.getEmailRoutingSettings(zoneId: self.zoneId)
            async let fetchRules = self.emailService.getEmailRoutingRules(zoneId: self.zoneId)
            async let fetchDests = self.emailService.getEmailDestinations(accountId: accId)
            async let fetchCatchAll = (try? await self.emailService.getCatchAllRule(zoneId: self.zoneId))

            let (newSettings, newRules, newDests, catchAll) = try await (fetchSettings, fetchRules, fetchDests, fetchCatchAll)
            self.settings = newSettings
            // The catch-all rule has its own section above; listing it again duplicated it.
            self.rules = newRules.filter { !$0.isCatchAll }
            self.destinations = newDests
            self.catchAllRule = catchAll
        }
    }

    func toggleEnabled(_ enabled: Bool) async {
        HapticManager.impact(.light)
        do {
            let updated: EmailRoutingSettings?
            if enabled {
                updated = try await emailService.enableEmailRouting(zoneId: zoneId)
            } else {
                updated = try await emailService.disableEmailRouting(zoneId: zoneId)
            }
            if let updated = updated {
                self.settings = updated
            } else {
                await fetchData()
            }
        } catch {
            reportActionError(error)
            await fetchData()
        }
    }

    func addDestination(email: String) async -> Bool {
        guard let accId = accountId, !accId.isEmpty else {
            reportActionFailure(Self.missingAccountMessage)
            return false
        }
        do {
            _ = try await emailService.createDestinationAddress(accountId: accId, email: email)
            HapticManager.notification(.success)
            await fetchData()
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    @discardableResult
    func deleteDestination(addressId: String) async -> Bool {
        guard let accId = accountId, !accId.isEmpty else {
            HapticManager.notification(.error)
            reportActionFailure(Self.missingAccountMessage)
            return false
        }
        do {
            try await emailService.deleteDestinationAddress(accountId: accId, addressId: addressId)
            destinations.removeAll { $0.id == addressId }
            HapticManager.notification(.success)
            return true
        } catch {
            HapticManager.notification(.error)
            reportActionError(error)
            return false
        }
    }

    /// Toggles the catch-all rule, keeping its current action. Sending "drop" unconditionally
    /// destroyed a configured forward (or Worker) action on every toggle.
    func toggleCatchAll(enabled: Bool) async {
        await updateCatchAll(enabled: enabled, action: nil, forwardTo: nil)
    }

    /// Sets the catch-all action: "drop", or "forward" to a verified destination.
    func setCatchAllAction(_ action: String, forwardTo: String?) async {
        await updateCatchAll(enabled: catchAllRule?.isEnabled ?? true, action: action, forwardTo: forwardTo)
    }

    private func updateCatchAll(enabled: Bool, action: String?, forwardTo: String?) async {
        HapticManager.impact(.light)
        let current = catchAllRule?.actions.first
        let resolvedAction = action ?? current?.type ?? "drop"
        guard resolvedAction == "drop" || resolvedAction == "forward" else {
            // A Worker catch-all cannot be written through this endpoint without losing it.
            reportActionFailure(
                String(localized: "Managed by a Worker (wrangler). Edit it in the Worker's configuration.")
            )
            return
        }
        let resolvedForward = forwardTo ?? (resolvedAction == "forward" ? current?.value?.first : nil)
        do {
            let updated = try await emailService.updateCatchAllRule(
                zoneId: zoneId, enabled: enabled, action: resolvedAction, forwardTo: resolvedForward
            )
            self.catchAllRule = updated
        } catch {
            reportActionError(error)
        }
    }

    /// Returns whether the rule was created, so a failed refresh after a successful
    /// create is not reported as a failed create (which invited duplicate retries).
    @discardableResult
    func createForwardRule(name: String, customAddress: String, destinationAddress: String) async -> Bool {
        let ruleInput = EmailRoutingRuleInput.forward(name: name, to: customAddress, destination: destinationAddress, enabled: true)
        errorMessage = nil

        do {
            _ = try await emailService.createEmailRoutingRule(zoneId: zoneId, rule: ruleInput)
            HapticManager.notification(.success)
            await fetchData()
            return true
        } catch {
            self.errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    /// Saves an edited rule. Returns whether it succeeded; the error is kept in `errorMessage` for the sheet.
    func updateRule(_ rule: EmailRoutingRule, matchAddress: String, destination: String?, enabled: Bool) async -> Bool {
        errorMessage = nil
        let body = EmailRoutingRuleEdit.payload(rule: rule, matchAddress: matchAddress, destination: destination, enabled: enabled)
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            _ = try await emailService.updateEmailRoutingRule(zoneId: zoneId, ruleId: rule.id, body: data)
            HapticManager.notification(.success)
            await fetchData()
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }

    @discardableResult
    func deleteRule(ruleId: String) async -> Bool {
        do {
            try await emailService.deleteEmailRoutingRule(zoneId: zoneId, ruleId: ruleId)
            rules.removeAll { $0.id == ruleId }
            HapticManager.notification(.success)
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }
}
