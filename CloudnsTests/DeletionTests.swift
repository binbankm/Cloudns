@testable import Cloudns
import Foundation
import Testing

// MARK: - Test doubles

private struct StubError: Error {}

/// DNS service double: delete calls succeed or fail on demand and are counted.
private final class StubDNSService: DNSServiceProtocol, @unchecked Sendable {
    var shouldFail = false
    private(set) var deleteCalls: [String] = []
    private(set) var batchCalls: [[String]] = []

    func getDNSRecords(zoneId: String, page: Int, perPage: Int, search: String?, type: String?, order: String, direction: String) async throws -> ([DNSRecord], ResultInfo?) {
        throw StubError()
    }

    func createDNSRecord(zoneId: String, payload: DNSRecordPayload) async throws -> DNSRecord { throw StubError() }
    func createDNSRecord(zoneId: String, record: DNSRecord) async throws -> DNSRecord { throw StubError() }
    func updateDNSRecord(zoneId: String, recordId: String, payload: DNSRecordPayload) async throws -> DNSRecord { throw StubError() }
    func updateDNSRecord(zoneId: String, recordId: String, record: DNSRecord) async throws -> DNSRecord { throw StubError() }
    func deleteDNSRecord(zoneId: String, recordId: String) async throws -> String {
        deleteCalls.append(recordId)
        if shouldFail { throw StubError() }
        return recordId
    }

    func batchDNSRecords(zoneId: String, deletes: [String]) async throws {
        batchCalls.append(deletes)
        if shouldFail { throw StubError() }
    }

    func exportDNSRecords(zoneId: String) async throws -> URL { throw StubError() }
    func importDNSRecords(zoneId: String, fileURL: URL) async throws { throw StubError() }
    func getDNSSEC(zoneId: String) async throws -> DNSSEC { throw StubError() }
    func updateDNSSEC(zoneId: String, status: String) async throws -> DNSSEC { throw StubError() }
}

private func sampleRecords() -> [DNSRecord] {
    [
        DNSRecord(id: "a1", type: "A", name: "panel.example.com", content: "192.0.2.1"),
        DNSRecord(id: "a2", type: "A", name: "panel2.example.com", content: "192.0.2.2"),
        DNSRecord(id: "a3", type: "A", name: "tv.example.com", content: "192.0.2.3")
    ]
}

@MainActor
private func makeViewModel(service: StubDNSService) -> DNSRecordsViewModel {
    let viewModel = DNSRecordsViewModel(zoneId: "unit-test-deletion-zone", dnsService: service)
    viewModel.records = sampleRecords()
    viewModel.totalCount = 3
    return viewModel
}

// MARK: - Pending deletion state

@Suite("Pending Deletion Tests")
struct PendingDeletionTests {
    @Test("Requesting a deletion only stores the item")
    func requestStoresItem() {
        var pending = PendingDeletion<String>()
        #expect(pending.isPresented == false)
        pending.request("a2")
        #expect(pending.isPresented)
        #expect(pending.item == "a2")
    }

    @Test("Cancel clears the request and returns nothing to delete")
    func cancelClears() {
        var pending = PendingDeletion<String>()
        pending.request("a2")
        pending.cancel()
        #expect(pending.isPresented == false)
        #expect(pending.confirm() == nil)
    }

    @Test("Dismissing the dialog behaves like cancel")
    func dismissClears() {
        var pending = PendingDeletion<String>()
        pending.request("a2")
        pending.isPresented = false
        #expect(pending.item == nil)
    }

    @Test("Confirm hands back the item once")
    func confirmReturnsOnce() {
        var pending = PendingDeletion<String>()
        pending.request("a2")
        #expect(pending.confirm() == "a2")
        #expect(pending.confirm() == nil)
    }
}

// MARK: - DNS records view model

@Suite("DNS Record Deletion Tests")
@MainActor
struct DNSRecordDeletionTests {
    @Test("Asking to delete and then cancelling leaves the records untouched")
    func cancelKeepsRecords() {
        let service = StubDNSService()
        let viewModel = makeViewModel(service: service)
        var pending = PendingDeletion<DNSRecord>()
        pending.request(viewModel.records[1])
        pending.cancel()
        #expect(viewModel.records.map(\.id) == ["a1", "a2", "a3"])
        #expect(viewModel.totalCount == 3)
        #expect(service.deleteCalls.isEmpty)
    }

    @Test("A confirmed delete removes the record after the API succeeds")
    func confirmedDeleteRemoves() async throws {
        let service = StubDNSService()
        let viewModel = makeViewModel(service: service)
        try await viewModel.deleteRecord(recordId: "a2")
        #expect(service.deleteCalls == ["a2"])
        #expect(viewModel.records.map(\.id) == ["a1", "a3"])
        #expect(viewModel.totalCount == 2)
    }

    @Test("A failed delete keeps the record in the list")
    func failedDeleteRollsBack() async {
        let service = StubDNSService()
        service.shouldFail = true
        let viewModel = makeViewModel(service: service)
        await #expect(throws: StubError.self) {
            try await viewModel.deleteRecord(recordId: "a2")
        }
        #expect(viewModel.records.map(\.id) == ["a1", "a2", "a3"])
        #expect(viewModel.totalCount == 3)
    }

    @Test("A failed batch delete keeps every selected record")
    func failedBatchDeleteRollsBack() async {
        let service = StubDNSService()
        service.shouldFail = true
        let viewModel = makeViewModel(service: service)
        await #expect(throws: StubError.self) {
            try await viewModel.deleteRecords(withIds: ["a1", "a3"])
        }
        #expect(viewModel.records.map(\.id) == ["a1", "a2", "a3"])
        #expect(viewModel.totalCount == 3)
    }

    @Test("A successful batch delete removes only the selected records")
    func batchDeleteRemoves() async throws {
        let service = StubDNSService()
        let viewModel = makeViewModel(service: service)
        try await viewModel.deleteRecords(withIds: ["a1", "a3"])
        #expect(Set(service.batchCalls.first ?? []) == ["a1", "a3"])
        #expect(viewModel.records.map(\.id) == ["a2"])
        #expect(viewModel.totalCount == 1)
    }
}

// MARK: - Action outcome tracking

@MainActor
private final class OutcomeProbe: BaseLoadableViewModel {
    var items = ["x", "y"]

    func failWithMessage() async { errorMessage = "failed" }
    func failWithToast() async { reportActionError(StubError()) }
    func succeed() async {}
}

@Suite("Action Outcome Tests")
@MainActor
struct ActionOutcomeTests {
    @Test("succeeded is false when the action records an error message")
    func errorMessageCountsAsFailure() async {
        let probe = OutcomeProbe()
        let ok = await probe.succeeded { await probe.failWithMessage() }
        #expect(ok == false)
    }

    @Test("succeeded is false when the action reports an error toast")
    func reportedErrorCountsAsFailure() async {
        let probe = OutcomeProbe()
        let ok = await probe.succeeded { await probe.failWithToast() }
        #expect(ok == false)
    }

    @Test("succeeded is true for an action that records no failure")
    func cleanActionSucceeds() async {
        let probe = OutcomeProbe()
        let ok = await probe.succeeded { await probe.succeed() }
        #expect(ok)
    }

    @Test("ConfirmedRemoval leaves the array unchanged when the operation throws")
    func confirmedRemovalRollsBack() async {
        let probe = OutcomeProbe()
        await #expect(throws: StubError.self) {
            try await ConfirmedRemoval.remove(from: probe, \.items, where: { $0 == "x" }) {
                throw StubError()
            }
        }
        #expect(probe.items == ["x", "y"])
    }

    @Test("ConfirmedRemoval removes matching elements after success")
    func confirmedRemovalRemoves() async throws {
        let probe = OutcomeProbe()
        let removed = try await ConfirmedRemoval.remove(from: probe, \.items, where: { $0 == "x" }) {}
        #expect(removed == 1)
        #expect(probe.items == ["y"])
    }
}
