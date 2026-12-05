import Foundation
import Combine
import SwiftUI

@MainActor
final class DNSRecordsViewModel: BaseLoadableViewModel {
    @Published var records: [DNSRecord] = []
    @Published var totalCount: Int = 0
    
    // Removed DNSSEC
    
    @Published var searchQuery: String = ""
    @Published var sortOption: String = "name"
    @Published var selectedType: String = "ALL"
    @Published var selectedProxyStatus: String = "ALL"
    
    var isFiltered: Bool {
        selectedType != "ALL" || selectedProxyStatus != "ALL"
    }
    
    func resetFilters() {
        selectedType = "ALL"
        selectedProxyStatus = "ALL"
    }
    
    var filteredRecords: [DNSRecord] {
        var result = records
        if selectedType != "ALL" {
            result = result.filter { $0.type.uppercased() == selectedType.uppercased() }
        }
        if selectedProxyStatus == "PROXIED" {
            result = result.filter { $0.proxied == true }
        } else if selectedProxyStatus == "DNS_ONLY" {
            result = result.filter { $0.proxied != true }
        }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return result
        }
        return result.filter { record in
            record.name.localizedStandardContains(trimmed) ||
            (record.content ?? "").localizedStandardContains(trimmed) ||
            record.type.localizedStandardContains(trimmed) ||
            (record.comment ?? "").localizedStandardContains(trimmed)
        }
    }
    
    private var cancellables = Set<AnyCancellable>()
    private var searchTask: Task<Void, Never>?
    
    private var currentPage = 1
    private var totalPages = 1
    /// Cached records only paint the screen instantly; the network is still queried once.
    private var hasLoadedFromNetwork = false
    
    private var cacheKey: String {
        SWRCacheStore.accountScopedKey("dns_records_\(zoneId)")
    }
    var canLoadMore: Bool {
        currentPage < totalPages
    }
    
    private let zoneId: String
    private let dnsService: DNSServiceProtocol
    
    init(zoneId: String, dnsService: DNSServiceProtocol = DNSService.shared) {
        self.zoneId = zoneId
        self.dnsService = dnsService
        super.init()
        
        $sortOption
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.searchTask?.cancel()
                self.searchTask = Task {
                    await self.fetchRecords(isRefresh: true)
                }
            }
            .store(in: &cancellables)
        
        // Search covers every record in the zone: when a query is typed and more pages
        // exist on the server, load the remaining pages before filtering locally.
        $searchQuery
            .dropFirst()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .removeDuplicates()
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] query in
                guard let self = self, !query.isEmpty, self.canLoadMore else { return }
                Task { await self.loadAllRemainingPages() }
            }
            .store(in: &cancellables)
    }
    
    /// Loads every remaining page (used by search so results are not limited to loaded pages).
    func loadAllRemainingPages() async {
        var guardCounter = 0
        while canLoadMore && guardCounter < 200 && !Task.isCancelled {
            let pageBefore = currentPage
            await fetchRecords()
            guardCounter += 1
            if errorMessage != nil || currentPage == pageBefore { break }
        }
    }
    
    /// Keeps the on-disk cache in sync after local mutations so a stale list is never shown later.
    private func persistCache() {
        let snapshot = records
        let key = cacheKey
        Task { await SWRCacheStore.shared.set(snapshot, forKey: key) }
    }
    
    func fetchRecords(isRefresh: Bool = false) async {
        if isRefresh {
            currentPage = 1
        }
        
        let scopedKey = cacheKey
        
        if !hasFetchedData && !isRefresh {
            if let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: [DNSRecord].self), !cached.isEmpty {
                self.records = cached
                self.totalCount = cached.count
                self.hasFetchedData = true
            }
        }
        
        guard !isLoading else { return }
        if !isRefresh && hasLoadedFromNetwork && !canLoadMore { return }
        
        await executeLoadingTask(clearError: isRefresh) {
            let (newRecords, resultInfo) = try await self.dnsService.getDNSRecords(
                zoneId: self.zoneId,
                page: self.currentPage,
                perPage: 50,
                search: nil,
                type: nil,
                order: self.sortOption,
                direction: self.sortOption == "name" ? "asc" : "desc"
            )
            
            if isRefresh || self.currentPage == 1 {
                self.records = newRecords
                await SWRCacheStore.shared.set(newRecords, forKey: scopedKey)
            } else {
                self.records.append(contentsOf: newRecords)
            }
            
            if let info = resultInfo {
                self.totalPages = info.totalPages
                self.currentPage = info.page + 1
                self.totalCount = info.totalCount
            } else {
                self.currentPage += 1
            }
            self.hasLoadedFromNetwork = true
            self.hasFetchedData = true
        }
    }
    
    func deleteRecords(withIds ids: Set<String>) {
        guard !ids.isEmpty else { return }
        HapticManager.notification(.warning)
        
        records.removeAll { ids.contains($0.id) }
        totalCount = max(0, totalCount - ids.count)
        persistCache()
        
        Task {
            do {
                try await self.dnsService.batchDNSRecords(zoneId: self.zoneId, deletes: Array(ids))
            } catch {
                self.errorMessage = "Failed to batch delete records: \(error.localizedDescription)"
                await self.fetchRecords(isRefresh: true)
            }
        }
    }
    
    func deleteRecord(at offsets: IndexSet) {
        let recordsToDelete = offsets.map { records[$0] }
        let idsToDelete = recordsToDelete.map { $0.id }
        
        HapticManager.notification(.warning)
        records.remove(atOffsets: offsets)
        self.totalCount = max(0, self.totalCount - idsToDelete.count)
        persistCache()
        
        Task {
            do {
                try await self.dnsService.batchDNSRecords(zoneId: self.zoneId, deletes: idsToDelete)
            } catch {
                self.errorMessage = "Failed to batch delete records: \(error.localizedDescription)"
                await self.fetchRecords(isRefresh: true)
            }
        }
    }
    
    func addRecord(payload: DNSRecordPayload) async throws {
        let newRecord = try await dnsService.createDNSRecord(zoneId: zoneId, payload: payload)
        self.records.insert(newRecord, at: 0)
        self.totalCount += 1
        persistCache()
    }
    
    func updateRecord(recordId: String, payload: DNSRecordPayload) async throws {
        let updatedRecord = try await dnsService.updateDNSRecord(zoneId: zoneId, recordId: recordId, payload: payload)
        if let index = self.records.firstIndex(where: { $0.id == recordId }) {
            self.records[index] = updatedRecord
        }
        persistCache()
    }
    
    func toggleProxy(for record: DNSRecord) async {
        guard record.proxiable == true else { return }
        let currentProxied = record.proxied ?? false
        let newProxied = !currentProxied
        
        // Optimistic UI update
        if let idx = records.firstIndex(where: { $0.id == record.id }) {
            var updated = records[idx]
            updated.proxied = newProxied
            records[idx] = updated
        }
        
        HapticManager.impact(.medium)
        
        do {
            let payload = DNSRecordPayload(
                type: record.type,
                name: record.name,
                content: record.content,
                ttl: record.ttl,
                proxied: newProxied,
                priority: record.priority,
                comment: record.comment,
                data: record.data
            )
            let updatedRecord = try await dnsService.updateDNSRecord(zoneId: zoneId, recordId: record.id, payload: payload)
            if let idx = records.firstIndex(where: { $0.id == record.id }) {
                records[idx] = updatedRecord
            }
            persistCache()
            ToastManager.shared.showSuccess(newProxied ? LocalizedStringKey("Proxy Enabled (Orange Cloud ☁️)") : LocalizedStringKey("Proxy Disabled (DNS Only)"), icon: "shield.lefthalf.filled")
        } catch {
            // Rollback on error
            if let idx = records.firstIndex(where: { $0.id == record.id }) {
                var rollback = records[idx]
                rollback.proxied = currentProxied
                records[idx] = rollback
            }
            ToastManager.shared.showError("Failed to Update Proxy Status")
        }
    }
    
    func deleteRecord(recordId: String) async throws {
        HapticManager.notification(.warning)
        _ = try await dnsService.deleteDNSRecord(zoneId: zoneId, recordId: recordId)
        self.records.removeAll { $0.id == recordId }
        self.totalCount = max(0, self.totalCount - 1)
        persistCache()
    }
    
    func exportRecords() async throws -> URL {
        isLoading = true
        defer { isLoading = false }
        return try await dnsService.exportDNSRecords(zoneId: zoneId)
    }
    
    func importRecords(fileURL: URL) async throws {
        isLoading = true
        errorMessage = nil
        do {
            try await dnsService.importDNSRecords(zoneId: zoneId, fileURL: fileURL)
            await fetchRecords(isRefresh: true)
        } catch {
            errorMessage = "Failed to import DNS records: \(error.localizedDescription)"
        }
        isLoading = false
    }
}
