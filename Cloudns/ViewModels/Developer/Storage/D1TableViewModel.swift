import Combine
import Foundation
import SwiftUI

// MARK: - D1TableViewModel

@MainActor
final class D1TableViewModel: BaseLoadableViewModel {
    let accountId: String
    let databaseId: String
    let tableName: String
    private let d1Service: D1ServiceProtocol

    @Published var columns: [D1ColumnInfo] = []
    @Published var rows: [[String: String]] = []
    @Published var rowItems: [D1TableRow] = []
    @Published var totalRowCount: Int = 0
    @Published var currentPage: Int = 1
    @Published var pageSize: Int = 50
    /// False for WITHOUT ROWID tables: rowid-based update/delete cannot
    /// address a row there and must not be attempted.
    private(set) var hasRowId = true

    init(
        accountId: String,
        databaseId: String,
        tableName: String,
        d1Service: D1ServiceProtocol = D1Service.shared
    ) {
        self.accountId = accountId
        self.databaseId = databaseId
        self.tableName = tableName
        self.d1Service = d1Service
        super.init()
    }

    private func quoteIdentifier(_ id: String) -> String {
        let escaped = id.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    var totalPages: Int {
        max(1, Int(ceil(Double(totalRowCount) / Double(pageSize))))
    }

    func loadTable() async {
        await executeLoadingTask {
            let quotedTable = self.quoteIdentifier(self.tableName)
            // 1. Fetch column metadata
            let pragmaResult = try await self.d1Service.executeD1Query(
                accountId: self.accountId,
                databaseId: self.databaseId,
                sql: "PRAGMA table_info(\(quotedTable));"
            )

            var fetchedCols: [D1ColumnInfo] = []
            for row in pragmaResult.rows {
                let name = row["name"] ?? ""
                let type = row["type"] ?? "TEXT"
                let notNull = (row["notnull"] == "1")
                let dflt = row["dflt_value"]
                // Composite keys report pk as 1, 2, … (position in the key).
                let pk = (Int(row["pk"] ?? "0") ?? 0) > 0 || row["pk"] == "true"
                if !name.isEmpty {
                    fetchedCols.append(D1ColumnInfo(
                        name: name,
                        type: type.uppercased(),
                        notNull: notNull,
                        defaultValue: dflt,
                        isPrimaryKey: pk
                    ))
                }
            }
            self.columns = fetchedCols

            // 2. Fetch row count
            let countResult = try await self.d1Service.executeD1Query(
                accountId: self.accountId,
                databaseId: self.databaseId,
                sql: "SELECT count(*) as count FROM \(quotedTable);"
            )
            if let firstCount = countResult.rows.first?["count"], let cnt = Int(firstCount) {
                self.totalRowCount = cnt
            }
            // Deleting the last row of the last page must not strand the
            // user on an empty page beyond the end.
            if self.currentPage > self.totalPages {
                self.currentPage = self.totalPages
            }

            // 3. Fetch rows for current page
            await self.fetchPageRows()
        }
    }

    func fetchPageRows() async {
        let offset = (currentPage - 1) * pageSize
        let quotedTable = quoteIdentifier(tableName)
        // ORDER BY rowid: LIMIT/OFFSET without it can repeat or skip rows
        // between pages.
        let sql = "SELECT rowid as _rowid_, * FROM \(quotedTable) ORDER BY rowid LIMIT \(pageSize) OFFSET \(offset);"
        do {
            let result = try await d1Service.executeD1Query(
                accountId: accountId,
                databaseId: databaseId,
                sql: sql
            )
            self.hasRowId = true
            self.rows = result.rows
            self.rowItems = result.rows.enumerated().map { D1TableRow(index: $0.offset, values: $0.element) }
        } catch {
            // Fallback for WITHOUT ROWID tables
            let fallbackSql = "SELECT * FROM \(quotedTable) LIMIT \(pageSize) OFFSET \(offset);"
            if let fallbackResult = try? await d1Service.executeD1Query(
                accountId: accountId,
                databaseId: databaseId,
                sql: fallbackSql
            ) {
                self.hasRowId = false
                self.rows = fallbackResult.rows
                self.rowItems = fallbackResult.rows.enumerated().map { D1TableRow(index: $0.offset, values: $0.element) }
            } else {
                self.errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            }
        }
    }

    func nextPage() async {
        guard currentPage < totalPages else { return }
        currentPage += 1
        isLoading = true
        await fetchPageRows()
        isLoading = false
    }

    func prevPage() async {
        guard currentPage > 1 else { return }
        currentPage -= 1
        isLoading = true
        await fetchPageRows()
        isLoading = false
    }

    func deleteRow(rowid: String) async -> Bool {
        guard hasRowId, let rowidValue = Int64(rowid) else {
            reportActionFailure(Self.staleItemMessage)
            return false
        }
        let quotedTable = quoteIdentifier(tableName)
        let sql = "DELETE FROM \(quotedTable) WHERE rowid = \(rowidValue);"
        do {
            _ = try await d1Service.executeD1Query(
                accountId: accountId,
                databaseId: databaseId,
                sql: sql
            )
            await loadTable()
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func insertRow(values: [String: String]) async -> Bool {
        // Filter out blank values to let SQLite handle AUTOINCREMENT and DEFAULT values properly
        let activePairs = values.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let quotedTable = quoteIdentifier(tableName)

        let sql: String
        if activePairs.isEmpty {
            sql = "INSERT INTO \(quotedTable) DEFAULT VALUES;"
        } else {
            let cols = activePairs.map { quoteIdentifier($0.key) }.joined(separator: ", ")
            let valPlaceholders = activePairs.map { pair -> String in
                let escaped = pair.value.replacingOccurrences(of: "'", with: "''")
                return "'\(escaped)'"
            }.joined(separator: ", ")
            sql = "INSERT INTO \(quotedTable) (\(cols)) VALUES (\(valPlaceholders));"
        }

        do {
            _ = try await d1Service.executeD1Query(
                accountId: accountId,
                databaseId: databaseId,
                sql: sql
            )
            await loadTable()
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }

    func updateRow(rowid: String, values: [String: String]) async -> Bool {
        guard hasRowId, let rowidValue = Int64(rowid) else {
            reportActionFailure(Self.staleItemMessage)
            return false
        }
        let setClauses = values.map { (k, v) -> String in
            let escaped = v.replacingOccurrences(of: "'", with: "''")
            return "\(quoteIdentifier(k)) = '\(escaped)'"
        }.joined(separator: ", ")

        guard !setClauses.isEmpty else { return false }

        let sql = "UPDATE \(quoteIdentifier(tableName)) SET \(setClauses) WHERE rowid = \(rowidValue);"
        do {
            _ = try await d1Service.executeD1Query(
                accountId: accountId,
                databaseId: databaseId,
                sql: sql
            )
            await loadTable()
            return true
        } catch {
            reportActionError(error)
            return false
        }
    }
}
