import Foundation

protocol D1ServiceProtocol: Sendable {
    func getD1Databases(accountId: String) async throws -> [D1Database]
    func listD1Databases(accountId: String) async throws -> [D1Database]
    func createD1Database(accountId: String, name: String, primaryLocationHint: String?) async throws -> D1Database
    func deleteD1Database(accountId: String, databaseId: String) async throws
    func executeD1Query(accountId: String, databaseId: String, sql: String) async throws -> D1QueryResult
}

final class D1Service: D1ServiceProtocol {
    static let shared = D1Service()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getD1Databases(accountId: String) async throws -> [D1Database] {
        try await listD1Databases(accountId: accountId)
    }

    func listD1Databases(accountId: String) async throws -> [D1Database] {
        try await PaginatedFetch.allPages(path: "accounts/\(accountId)/d1/database", perPage: 100)
    }

    func createD1Database(accountId: String, name: String, primaryLocationHint: String? = nil) async throws -> D1Database {
        var payload: [String: Any] = ["name": name]
        if let loc = primaryLocationHint, !loc.isEmpty { payload["primary_location_hint"] = loc }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/d1/database", method: "POST", body: data)
        let (db, _): (D1Database?, ResultInfo?) = try await client.performRequest(request)
        guard let database = db else { throw APIError.cloudflareError("Failed to create D1 database") }
        return database
    }

    func deleteD1Database(accountId: String, databaseId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/d1/database/\(databaseId)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func executeD1Query(accountId: String, databaseId: String, sql: String) async throws -> D1QueryResult {
        let payload: [String: Any] = ["sql": sql]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/d1/database/\(databaseId)/query", method: "POST", body: data)
        let rawData = try await client.performDataRequest(request)
        let jsonStr = String(data: rawData, encoding: .utf8)

        if let rootObj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] {
            if let errors = rootObj["errors"] as? [[String: Any]], !errors.isEmpty {
                let msgs = errors.compactMap { $0["message"] as? String }
                let errorMsg = msgs.isEmpty ? "D1 query execution failed" : msgs.joined(separator: "; ")
                throw APIError.cloudflareError(errorMsg)
            }
            if let success = rootObj["success"] as? Bool, !success {
                throw APIError.cloudflareError("D1 query returned unsuccessful status")
            }
            if let results = rootObj["result"] as? [[String: Any]], !results.isEmpty {
                // Multi-statement SQL returns one entry per statement;
                // showing only the first silently drops the rest.
                var merged = try parseD1Payload(results[0], sql: sql, rawJson: jsonStr)
                for extra in results.dropFirst() {
                    let part = try parseD1Payload(extra, sql: sql, rawJson: jsonStr)
                    merged = D1QueryResult(
                        success: merged.success && part.success,
                        query: sql,
                        durationMs: merged.durationMs + part.durationMs,
                        rowsRead: merged.rowsRead + part.rowsRead,
                        rowsWritten: merged.rowsWritten + part.rowsWritten,
                        columns: Array(Set(merged.columns).union(part.columns)).sorted(),
                        rows: merged.rows + part.rows,
                        rawJson: jsonStr
                    )
                }
                return merged
            }
            if let resultObj = rootObj["result"] as? [String: Any] {
                return try parseD1Payload(resultObj, sql: sql, rawJson: jsonStr)
            }
        }

        if let jsonArray = try? JSONSerialization.jsonObject(with: rawData) as? [[String: Any]],
           let first = jsonArray.first {
            return try parseD1Payload(first, sql: sql, rawJson: jsonStr)
        }

        throw APIError.decodingError("Invalid or unexpected D1 response structure")
    }

    private func parseD1Payload(_ dict: [String: Any], sql: String, rawJson: String?) throws -> D1QueryResult {
        if let errors = dict["errors"] as? [[String: Any]], !errors.isEmpty {
            let msgs = errors.compactMap { $0["message"] as? String }
            let errorMsg = msgs.isEmpty ? "D1 query execution failed" : msgs.joined(separator: "; ")
            throw APIError.cloudflareError(errorMsg)
        }
        let success = (dict["success"] as? Bool) ?? true
        if !success {
            let errorMsg = (dict["error"] as? String) ?? "D1 query returned unsuccessful status"
            throw APIError.cloudflareError(errorMsg)
        }
        let meta = dict["meta"] as? [String: Any]
        let duration = (meta?["duration"] as? Double) ?? 0
        let rowsRead = (meta?["rows_read"] as? Int) ?? 0
        let rowsWritten = (meta?["rows_written"] as? Int) ?? 0

        var columns: [String] = []
        var rows: [[String: String]] = []

        if let resultsList = dict["results"] as? [[String: Any]] {
            // Union across rows: sparse rows must not hide columns that
            // only appear in later rows.
            columns = Array(Set(resultsList.flatMap(\.keys))).sorted()
            for item in resultsList {
                var rowMap: [String: String] = [:]
                for (k, v) in item {
                    rowMap[k] = Self.displayValue(v)
                }
                rows.append(rowMap)
            }
        }
        return D1QueryResult(success: success, query: sql, durationMs: duration, rowsRead: rowsRead, rowsWritten: rowsWritten, columns: columns, rows: rows, rawJson: rawJson)
    }

    private static func displayValue(_ value: Any) -> String {
        if value is NSNull { return "NULL" }
        if let number = value as? NSNumber {
            // JSON booleans bridge to NSNumber; "\(value)" would print 1/0.
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let text = value as? String { return text }
        if let data = try? JSONSerialization.data(withJSONObject: value),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "\(value)"
    }
}
