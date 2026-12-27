import Combine
import Foundation
import SwiftUI

@MainActor
final class AuditLogsViewModel: BaseLoadableViewModel {
    let accountId: String
    private let auditLogService: AuditLogServiceProtocol
    private let zoneService: ZoneServiceProtocol

    @Published var logs: [AuditLog] = []
    @Published var searchText: String = ""
    private var loadGeneration = 0

    init(
        accountId: String,
        auditLogService: AuditLogServiceProtocol = AuditLogService.shared,
        zoneService: ZoneServiceProtocol = ZoneService.shared
    ) {
        self.accountId = accountId
        self.auditLogService = auditLogService
        self.zoneService = zoneService
        super.init()
    }

    var filteredLogs: [AuditLog] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty { return logs }
        return logs.filter { log in
            let fields = [
                log.displayActionKey, log.friendlyResourceTypeKey,
                log.action?.type, log.action?.info,
                log.actor?.email, log.actor?.type, log.actor?.ip,
                log.resource?.type, log.resource?.id,
                log.zone?.name, log.zone?.id, log.interface
            ]
            if fields.contains(where: { $0?.localizedStandardContains(query) ?? false }) {
                return true
            }
            // The summary line is built from metadata (record name, script name, …),
            // so search those values too instead of two hard-coded keys.
            return log.metadata?.values.contains {
                $0.stringValue?.localizedStandardContains(query) ?? false
            } ?? false
        }
    }

    func fetchLogs() async {
        loadGeneration += 1
        let generation = loadGeneration
        await executeLoadingTask {
            var targetAccountId = self.accountId
            if targetAccountId.isEmpty {
                targetAccountId = await CloudflareAccountSelection.resolveAccountId(using: self.zoneService)
            }

            guard !targetAccountId.isEmpty else {
                // Not an empty log: without an account nothing was ever loaded.
                self.logs = []
                self.errorMessage = String(localized: "Active account ID not found")
                return
            }

            let loaded = try await self.auditLogService.getAuditLogs(accountId: targetAccountId)
            guard generation == self.loadGeneration else { return }
            self.logs = loaded
        }
    }
}
