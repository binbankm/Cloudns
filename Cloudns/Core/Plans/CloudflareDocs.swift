import Foundation

// MARK: - Cloudflare documentation links

/// Official Cloudflare documentation pages linked from feature pages ("Learn More").
/// Each URL was opened and checked on 2026-12-26.
enum CloudflareDocs {
    static let ssl = page("https://developers.cloudflare.com/ssl/")
    static let cache = page("https://developers.cloudflare.com/cache/")
    static let waf = page("https://developers.cloudflare.com/waf/")
    static let speed = page("https://developers.cloudflare.com/speed/")
    static let network = page("https://developers.cloudflare.com/network/")
    static let scrapeShield = page("https://developers.cloudflare.com/waf/tools/scrape-shield/")
    /// Dashboard page (My Profile → API Tokens) where the Global API Key is viewed, per Cloudflare's
    /// "Get Global API key (legacy)" doc.
    static let apiTokensDashboard = page("https://dash.cloudflare.com/profile/api-tokens")

    private static func page(_ string: String) -> URL? {
        URL(string: string)
    }
}
