import Foundation

// MARK: - PaginatedFetch

/// Helpers that follow Cloudflare list pagination so screens see every item,
/// not only the first page returned by default.
enum PaginatedFetch {
    /// Safety cap so a misbehaving endpoint can never loop forever.
    static let defaultMaxPages = 50

    /// Follows `page` / `per_page` pagination.
    ///
    /// Stopping rules, in order: an empty page, `result_info.total_count` reached,
    /// `result_info.total_pages` reached, or a page shorter than `perPage`.
    /// Several endpoints (accounts, D1 databases, …) report `total_count` but no
    /// `total_pages`; treating the missing `total_pages` as 1 truncated those lists
    /// to the first page. A page identical to the previous one also stops the loop,
    /// so an endpoint that ignores `page` cannot duplicate its first page.
    ///
    /// Reaching `maxPages` with pages outstanding throws, unless `allowTruncation`
    /// is set for callers that deliberately want only the most recent entries.
    static func allPages<T: Codable & Sendable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        perPage: Int,
        maxPages: Int = defaultMaxPages,
        allowTruncation: Bool = false
    ) async throws -> [T] {
        let client = HTTPNetworkClient.shared
        let factory = AuthenticatedRequestFactory.shared
        let baseItems = queryItems.filter { $0.name != "page" && $0.name != "per_page" }
        var all: [T] = []
        var previousPageData: Data?
        var page = 1
        while page <= maxPages {
            var items = baseItems
            items.append(URLQueryItem(name: "page", value: "\(page)"))
            items.append(URLQueryItem(name: "per_page", value: "\(perPage)"))
            let request = try factory.createAuthenticatedRequest(path: path, queryItems: items)
            let (result, info): ([T]?, ResultInfo?) = try await client.performRequest(request)
            // A list endpoint answering success with no result is malformed,
            // not an empty list.
            guard let pageItems = result else { throw APIError.invalidResponse }

            if pageItems.isEmpty {
                // Empty page before the reported end = truncated data.
                if let info, info.totalCount > all.count || info.totalPages > page {
                    throw APIError.invalidResponse
                }
                return all
            }

            if let pageData = try? JSONEncoder().encode(pageItems) {
                // The endpoint ignored `page` and repeated itself; appending
                // again would duplicate every item.
                if pageData == previousPageData { return all }
                previousPageData = pageData
            }
            all.append(contentsOf: pageItems)

            if let info, info.totalCount > 0, all.count >= info.totalCount { return all }
            if let info, info.totalPages > 1, page >= info.totalPages { return all }
            if pageItems.count < perPage { return all }
            page += 1
        }
        if allowTruncation { return all }
        // Ran out of the safety cap with pages still outstanding: returning the
        // partial list as complete would silently hide the rest.
        throw APIError.cloudflareError("This list has too many items to load completely. Narrow it down and try again.")
    }

    /// Follows cursor pagination until the cursor is empty. The next cursor is read
    /// from `result_info.cursor`, falling back to `result_info.cursors.after`
    /// (rules lists, Durable Object objects). Reaching `maxPages` with a cursor
    /// outstanding throws unless `allowTruncation` is set.
    static func allCursorPages<T: Codable & Sendable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        maxPages: Int = defaultMaxPages,
        allowTruncation: Bool = false
    ) async throws -> [T] {
        let client = HTTPNetworkClient.shared
        let factory = AuthenticatedRequestFactory.shared
        let baseItems = queryItems.filter { $0.name != "cursor" }
        var all: [T] = []
        var cursor: String?
        var seenCursors: Set<String> = []
        var pages = 0
        repeat {
            var items = baseItems
            if let cursor {
                items.append(URLQueryItem(name: "cursor", value: cursor))
            }
            let request = try factory.createAuthenticatedRequest(path: path, queryItems: items)
            let (result, info): ([T]?, ResultInfo?) = try await client.performRequest(request)
            guard let pageItems = result else { throw APIError.invalidResponse }
            all.append(contentsOf: pageItems)
            pages += 1
            guard let next = info?.cursor ?? info?.cursors?.after, !next.isEmpty else { return all }
            // A repeated cursor (A→B→A) would loop and duplicate items.
            guard seenCursors.insert(next).inserted else { throw APIError.invalidResponse }
            cursor = next
        } while pages < maxPages
        if allowTruncation { return all }
        throw APIError.cloudflareError("This list has too many items to load completely. Narrow it down and try again.")
    }
}
