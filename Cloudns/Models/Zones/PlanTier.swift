import Foundation

// MARK: - Plan Tier Enum

/// Cloudflare zone plan tier.
///
/// `unknown` means the plan could not be determined. Callers must never treat
/// `unknown` as Free: unknown plans are not blocked locally and the Cloudflare
/// API remains the final authority.
public enum PlanTier: String, Codable, Sendable, CaseIterable {
    case free
    case pro
    case business
    case enterprise
    case unknown

    /// Ordering used for "at least" comparisons. `nil` for `unknown`.
    public var rank: Int? {
        switch self {
        case .free: return 0
        case .pro: return 1
        case .business: return 2
        case .enterprise: return 3
        case .unknown: return nil
        }
    }

    public var isKnown: Bool { self != .unknown }

    /// Plan names are Cloudflare product names and stay in English, except `unknown`.
    public var displayName: String {
        switch self {
        case .free: return "Free"
        case .pro: return "Pro"
        case .business: return "Business"
        case .enterprise: return "Enterprise"
        case .unknown: return String(localized: "Unknown Plan")
        }
    }

    /// Returns `true`/`false` when both tiers are known, `nil` when either tier is unknown.
    public func isAtLeast(_ other: PlanTier) -> Bool? {
        guard let lhs = rank, let rhs = other.rank else { return nil }
        return lhs >= rhs
    }

    /// Maps a zone subscription `rate_plan.id` to a tier using exact, documented IDs only.
    ///
    /// Sources (checked 2026-12-24):
    /// - https://developers.cloudflare.com/api/zones/subscriptions/methods/create/
    ///   (free, lite, pro, pro_plus, business, enterprise, partners_free, partners_pro,
    ///   partners_business, partners_enterprise, partners_ent)
    /// - https://developers.cloudflare.com/tenant/reference/subscriptions (updated 2026-11-25)
    ///   (PARTNERS_BIZ, CF_FREE, CF_PRO_20_20, CF_BIZ, msp_biz)
    ///
    /// `lite` is listed by the API but its feature tier is not documented, so it maps to `unknown`.
    /// `pro_plus` is treated as Pro (lower bound) because its extra entitlements are not documented.
    public static func fromRatePlanId(_ id: String?) -> PlanTier {
        guard let raw = id?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return .unknown
        }
        switch raw {
        case "free", "partners_free", "cf_free":
            return .free
        case "pro", "pro_plus", "partners_pro", "cf_pro_20_20":
            return .pro
        case "business", "partners_business", "partners_biz", "cf_biz", "msp_biz":
            return .business
        case "enterprise", "partners_enterprise", "partners_ent":
            return .enterprise
        default:
            return .unknown
        }
    }

    /// Maps a single legacy token (`plan.legacy_id` or the first word of `plan.name`).
    /// Only the four exact plan words and the documented rate-plan ids are
    /// accepted; anything else is `unknown` (never guessed by substring).
    public static func fromLegacyToken(_ token: String?) -> PlanTier {
        guard let raw = token?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return .unknown
        }
        switch raw {
        case "free": return .free
        case "pro": return .pro
        case "business": return .business
        case "enterprise": return .enterprise
        default: return fromRatePlanId(raw)
        }
    }
}
