import Foundation

protocol AuditLogServiceProtocol: Sendable {
    func getAuditLogs(accountId: String) async throws -> [AuditLog]
}

final class AuditLogService: AuditLogServiceProtocol {
    static let shared = AuditLogService()

    private init() {}

    func getAuditLogs(accountId: String) async throws -> [AuditLog] {
        try await PaginatedFetch.allCursorPages(
            path: "accounts/\(accountId)/audit_logs",
            queryItems: [URLQueryItem(name: "limit", value: "100")],
            maxPages: 5,
            allowTruncation: true
        )
    }
}
