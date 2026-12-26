import Foundation

// MARK: - Error presentation

/// An error as the user sees it: a localized summary, plus the original text kept for a "Details"
/// disclosure when the summary replaced it.
struct PresentedError: Equatable, Sendable {
    let summary: String
    /// Cloudflare's own message, shown folded; `nil` when the summary already is the whole message.
    let detail: String?
}

/// Turns error text (usually `APIError.cloudflareError`'s "message (Code N)") into something the user
/// can read in their language. Cloudflare answers in English, so raw messages are never the headline
/// outside an English UI: known codes get a specific summary, other codes a generic one with the code.
enum CloudflareErrorPresenter {
    enum Kind: Equatable, Sendable {
        case notFound
        case authentication
        case rateLimited
    }

    /// Codes from Cloudflare's API v4 error responses.
    /// 7000 "No route for that URI", 7003 "Could not route to …, perhaps your object identifier is invalid?",
    /// 81044 "Record does not exist", 10007 Workers script not found.
    static let notFoundCodes: Set<Int> = [7000, 7003, 81044, 10007]
    /// 6003 "Invalid request headers", 6103 "Invalid format for X-Auth-Key header", 9103 "Unknown X-Auth-Key
    /// or X-Auth-Email", 9106 "Missing X-Auth-Key, X-Auth-Email or Authorization headers",
    /// 9109 "Invalid access token", 10000 "Authentication error".
    static let authenticationCodes: Set<Int> = [6003, 6103, 9103, 9106, 9109, 10000]
    /// 971 "Please wait and consider throttling your request speed".
    static let rateLimitCodes: Set<Int> = [971]

    static func kind(forCode code: Int) -> Kind? {
        if notFoundCodes.contains(code) { return .notFound }
        if authenticationCodes.contains(code) { return .authentication }
        if rateLimitCodes.contains(code) { return .rateLimited }
        return nil
    }

    static func summary(for kind: Kind) -> String {
        switch kind {
        case .notFound:
            return String(localized: "Couldn't find this item. It may have been deleted, or the link has an invalid ID.")
        case .authentication:
            return String(localized: "Cloudflare rejected the email or Global API Key. Check them in Settings.")
        case .rateLimited:
            return String(localized: "Too many requests to Cloudflare. Wait a moment and try again.")
        }
    }

    /// All "(Code N)" values in `raw`, in order.
    static func codes(in raw: String) -> [Int] {
        let pattern = #"\(Code (\d+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(raw.startIndex..., in: raw)
        return regex.matches(in: raw, range: range).compactMap { match in
            Range(match.range(at: 1), in: raw).flatMap { Int(raw[$0]) }
        }
    }

    /// - Parameter language: the UI language (`Bundle.main.preferredLocalizations.first`); raw English
    ///   without a code is only shown as-is in an English UI.
    static func present(_ raw: String, language: String = Bundle.main.preferredLocalizations.first ?? "en") -> PresentedError {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let codes = codes(in: text)
        if let kind = codes.lazy.compactMap(kind(forCode:)).first {
            return PresentedError(summary: summary(for: kind), detail: text)
        }
        let isEnglishUI = language.lowercased().hasPrefix("en")
        // `String(code)` keeps the code as Cloudflare prints it ("1004", not "1,004").
        if let code = codes.first {
            if isEnglishUI { return PresentedError(summary: text, detail: nil) }
            return PresentedError(summary: String(localized: "Cloudflare returned an error (code \(String(code)))."), detail: text)
        }
        // App messages arrive already translated; untranslated ASCII text is Cloudflare's or the system's.
        if isEnglishUI || text.isEmpty || !text.allSatisfy(\.isASCII) {
            return PresentedError(summary: text, detail: nil)
        }
        return PresentedError(summary: String(localized: "The request failed. See Details for Cloudflare's message."), detail: text)
    }
}
