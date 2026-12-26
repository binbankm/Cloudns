import Combine
import Foundation
import SwiftUI

@MainActor
final class D1ConsoleViewModel: BaseLoadableViewModel {
    let accountId: String
    let database: D1Database
    private let d1Service: D1ServiceProtocol

    @Published var tables: [String] = []
    @Published var sqlInput: String = "SELECT name, type FROM sqlite_master WHERE type='table';"
    @Published var queryResult: D1QueryResult?
    @Published var isExecuting = false
    @Published var isLoadingTables = false
    @Published var tablesError: String?

    let sqlPresets: [(name: String, sql: String)] = [
        ("Table List", "SELECT name, type FROM sqlite_master WHERE type='table';"),
        ("All Sequences", "SELECT * FROM sqlite_sequence;"),
        ("Table Info", "PRAGMA table_list;")
    ]

    init(accountId: String, database: D1Database, d1Service: D1ServiceProtocol = D1Service.shared) {
        self.accountId = accountId
        self.database = database
        self.d1Service = d1Service
        super.init()
    }

    func fetchTables() async {
        isLoadingTables = true
        tablesError = nil
        do {
            let sql = "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '_cf_%' ORDER BY name;"
            let res = try await d1Service.executeD1Query(accountId: accountId, databaseId: database.uuid, sql: sql)
            self.tables = res.rows.compactMap { $0["name"] }
        } catch {
            // Keep any known tables; a failed refresh is not an empty database.
            self.tablesError = error.localizedDescription
        }
        isLoadingTables = false
    }

    func runQuery() async {
        let trimmed = sqlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isExecuting = true
        errorMessage = nil

        do {
            self.queryResult = try await d1Service.executeD1Query(accountId: accountId, databaseId: database.uuid, sql: trimmed)
            if trimmed.localizedStandardContains("CREATE TABLE") || trimmed.localizedStandardContains("DROP TABLE") {
                await fetchTables()
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }

        isExecuting = false
    }
}
