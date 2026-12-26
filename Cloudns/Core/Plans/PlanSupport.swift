import Foundation

// MARK: - QuotaUsage

/// "Used n / limit" math for plan quotas. `limit == nil` means the limit is unknown
/// (unknown plan or undocumented number): only the used count is shown and nothing is blocked.
public struct QuotaUsage: Equatable, Sendable {
    public let used: Int
    public let limit: Int?

    public init(used: Int, limit: Int?) {
        self.used = max(0, used)
        self.limit = limit.map { max(0, $0) }
    }

    public var isLimitKnown: Bool { limit != nil }

    /// `true` only when the limit is known and reached.
    public var isFull: Bool {
        guard let limit else { return false }
        return used >= limit
    }

    public var remaining: Int? {
        guard let limit else { return nil }
        return max(0, limit - used)
    }

    /// 0...1 progress, `nil` when the limit is unknown. A zero limit counts as full.
    public var fraction: Double? {
        guard let limit else { return nil }
        guard limit > 0 else { return 1 }
        return min(1, Double(used) / Double(limit))
    }
}

// MARK: - Upgrade links

public enum CloudflareUpgradeLinks {
    /// Dashboard deep link that asks the user to pick the account and zone, then opens the zone
    /// overview where "Active Subscriptions → Change" lives.
    /// Deep link format: https://blog.cloudflare.com/deeplinks-and-scrollanchor (checked 2026-12-24).
    /// Change plan steps: https://developers.cloudflare.com/billing/manage/change-plan/ (updated 2026-06-30).
    public static let dashboard = URL(string: "https://dash.cloudflare.com/?to=/:account/:zone")
    public static let changePlanDocs = URL(string: "https://developers.cloudflare.com/billing/manage/change-plan/")
    /// "Load balancing is an add-on for your account" (updated 2026-04-16).
    public static let enableLoadBalancingDocs = URL(string: "https://developers.cloudflare.com/load-balancing/get-started/enable-load-balancing")
}

// MARK: - PlanErrorTranslator

/// Recognises Cloudflare error messages that mean "not available on this plan / quota reached".
///
/// Heuristic: Cloudflare does not publish one error code for plan restrictions, so this matches
/// keywords in the error text, plus error codes seen on a live Free zone (2026-12-25, gun.xx.kg write test).
/// The original Cloudflare message is always kept and shown as well.
public enum PlanErrorTranslator {
    private static let keywords: [String] = [
        "not entitled",
        // e.g. "firewallaccessrules.api.not_entitled.country_block" (Code 10016)
        "not_entitled",
        // e.g. "health checks disabled for zone: validation failed" (Code 1002)
        "disabled for zone",
        "entitlement",
        "your plan",
        "this plan",
        "current plan",
        "plan does not",
        "plan level",
        "upgrade your",
        "requires an enterprise",
        "only available on",
        "only available for",
        "exceeded the maximum",
        "maximum number of rules",
        "quota",
        "not enabled for your account",
        "does not have access to this product"
    ]

    /// Codes that always mean a plan limit (live Free zone, 2026-12-25):
    /// 10016 IP Access country block not entitled, 50001 rules in a phase over the plan maximum,
    /// 9300 DNS record tags over the plan quota.
    private static let planCodes: Set<Int> = [10016, 50001, 9300]

    public static func isPlanRestriction(_ message: String?) -> Bool {
        guard let lower = message?.lowercased(), !lower.isEmpty else { return false }
        if keywords.contains(where: { lower.contains($0) }) { return true }
        guard let code = errorCode(in: lower) else { return false }
        if planCodes.contains(code) { return true }
        // 1002 is a generic validation code; it only means "plan" on the Health Checks endpoint.
        return code == 1002 && lower.contains("health check")
    }

    /// The Cloudflare error code appended as "(Code 1234)" by `APIError`.
    static func errorCode(in message: String) -> Int? {
        guard let range = message.range(of: #"\(code (\d+)\)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let digits = message[range].filter(\.isNumber)
        return Int(digits)
    }

    /// Localized explanation shown above the original Cloudflare message.
    public static var localizedExplanation: String {
        String(localized: "Cloudflare rejected this because the current plan does not include it or its quota is used up.")
    }
}

// MARK: - Load Balancing availability

/// Load Balancing is a paid account add-on ("Load balancing is an add-on for your account",
/// load-balancing/get-started/enable-load-balancing, updated 2026-04-16). The API has no documented
/// "is subscribed" flag for this app to read, so a failed load balancer request is classified by its
/// error text. Heuristic, not verified against an unsubscribed account.
public enum LoadBalancingAvailability {
    private static let keywords: [String] = [
        "not enabled",
        "not entitled",
        "does not have access",
        "subscription",
        "load balancing is not"
    ]

    public static func looksNotSubscribed(_ message: String?) -> Bool {
        guard let lower = message?.lowercased(), !lower.isEmpty else { return false }
        return keywords.contains { lower.contains($0) } || PlanErrorTranslator.isPlanRestriction(lower)
    }
}
