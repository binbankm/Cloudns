import Foundation

// MARK: - PaginatedFetch

/// Helpers that follow Cloudflare list pagination so screens see every item,
/// not only the first page returned by default.
enum PaginatedFetch {
    /// Safety cap so a misbehaving endpoint can never loop forever.
    static let defaultMaxPages = 50
    
    /// Follows `page` / `per_page` pagination until `result_info.total_pages` is reached
    /// (or, when the endpoint omits totals, until a page comes back shorter than `perPage`).
    static func allPages<T: Codable & Sendable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        perPage: Int,
        maxPages: Int = defaultMaxPages
    ) async throws -> [T] {
        let client = HTTPNetworkClient.shared
        let factory = AuthenticatedRequestFactory.shared
        var all: [T] = []
        var page = 1
        while page <= maxPages {
            var items = queryItems
            items.append(URLQueryItem(name: "page", value: "\(page)"))
            items.append(URLQueryItem(name: "per_page", value: "\(perPage)"))
            let request = try factory.createAuthenticatedRequest(path: path, queryItems: items)
            let (result, info): ([T]?, ResultInfo?) = try await client.performRequest(request)
            let pageItems = result ?? []
            all.append(contentsOf: pageItems)
            
            guard !pageItems.isEmpty else { break }
            if let info, info.totalCount > 0 || info.totalPages > 1 {
                // Totals present: stop at the last reported page.
                if page >= info.totalPages { break }
            } else if pageItems.count < perPage {
                // No totals: a short page means it was the last one.
                break
            }
            page += 1
        }
        return all
    }
    
    /// Follows `cursor` pagination (`result_info.cursor`) until the cursor is empty.
    static func allCursorPages<T: Codable & Sendable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        maxPages: Int = defaultMaxPages
    ) async throws -> [T] {
        let client = HTTPNetworkClient.shared
        let factory = AuthenticatedRequestFactory.shared
        var all: [T] = []
        var cursor: String?
        var pages = 0
        repeat {
            var items = queryItems
            if let cursor {
                items.append(URLQueryItem(name: "cursor", value: cursor))
            }
            let request = try factory.createAuthenticatedRequest(path: path, queryItems: items)
            let (result, info): ([T]?, ResultInfo?) = try await client.performRequest(request)
            all.append(contentsOf: result ?? [])
            pages += 1
            guard let next = info?.cursor, !next.isEmpty, next != cursor else { break }
            cursor = next
        } while pages < maxPages
        return all
    }
}
