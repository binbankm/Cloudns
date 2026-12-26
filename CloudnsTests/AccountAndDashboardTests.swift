@testable import Cloudns
import Foundation
import Testing

// MARK: - Cloudflare account selection

@Suite("Cloudflare Account Selection Tests")
struct CloudflareAccountSelectionTests {
    private let accounts = [
        Account(id: "a1", name: "Personal"),
        Account(id: "a2", name: "Work")
    ]

    private func makeDefaults() throws -> UserDefaults {
        let suite = "cloudns.tests.\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: suite))
    }

    @Test("Stored account wins when it is still in the list")
    func storedAccountWins() {
        #expect(CloudflareAccountSelection.resolve(accounts, storedId: "a2")?.id == "a2")
    }

    @Test("Falls back to the first account when nothing or a stale ID is stored")
    func fallsBackToFirst() {
        #expect(CloudflareAccountSelection.resolve(accounts, storedId: nil)?.id == "a1")
        #expect(CloudflareAccountSelection.resolve(accounts, storedId: "gone")?.id == "a1")
        #expect(CloudflareAccountSelection.resolve([], storedId: "a1") == nil)
    }

    @Test("Switcher only appears with more than one account")
    func switcherVisibility() {
        #expect(!CloudflareAccountSelection.showsSwitcher(for: []))
        #expect(!CloudflareAccountSelection.showsSwitcher(for: [accounts[0]]))
        #expect(CloudflareAccountSelection.showsSwitcher(for: accounts))
    }

    @Test("Choice is stored per login email")
    func storedPerLogin() throws {
        let defaults = try makeDefaults()
        defaults.set("Me@Example.com", forKey: AppStorageKey.activeAccountEmail)
        CloudflareAccountSelection.store(accountId: "a2", in: defaults)
        #expect(CloudflareAccountSelection.storedAccountId(in: defaults) == "a2")

        defaults.set("other@example.com", forKey: AppStorageKey.activeAccountEmail)
        #expect(CloudflareAccountSelection.storedAccountId(in: defaults) == nil)

        defaults.set("me@example.com", forKey: AppStorageKey.activeAccountEmail)
        #expect(CloudflareAccountSelection.storedAccountId(in: defaults) == "a2")
    }

    @Test("Storage key normalises the login and handles an empty one")
    func storageKey() {
        #expect(CloudflareAccountSelection.storageKey(forLogin: " A@B.com ") == CloudflareAccountSelection.keyPrefix + "a@b.com")
        #expect(CloudflareAccountSelection.storageKey(forLogin: "") == CloudflareAccountSelection.keyPrefix + "default")
    }
}

// MARK: - Dashboard cards

@Suite("Dashboard Card Outcome Tests")
struct DashboardCardOutcomeTests {
    private struct SampleError: LocalizedError {
        var errorDescription: String? { "Authentication error" }
    }

    @Test("A card fails when any of its requests failed")
    func firstError() {
        #expect(DashboardCardOutcome.firstError([nil, nil]) == nil)
        #expect(DashboardCardOutcome.firstError([nil, "R2 failed", "D1 failed"]) == "R2 failed")
        #expect(DashboardCardOutcome.firstError(["", nil]) == nil)
    }

    @Test("Failure message is empty for success and cancellation")
    func failureMessage() {
        let ok: Result<Int, Error> = .success(3)
        let cancelled: Result<Int, Error> = .failure(CancellationError())
        let failed: Result<Int, Error> = .failure(SampleError())
        #expect(ok.failureMessage == nil)
        #expect(cancelled.failureMessage == nil)
        #expect(failed.failureMessage?.isEmpty == false)
    }

    @Test("Account-scoped cards exclude the zones card")
    func accountScoped() {
        #expect(!DashboardCard.accountScoped.contains(.zones))
        #expect(Set(DashboardCard.accountScoped).union([.zones]) == Set(DashboardCard.allCases))
    }
}
