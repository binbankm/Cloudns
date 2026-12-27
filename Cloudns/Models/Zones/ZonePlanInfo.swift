import Foundation

// MARK: - ZonePlanInfo

/// Resolved Cloudflare plan of one zone, plus where the answer came from.
public struct ZonePlanInfo: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        /// `GET /zones/{id}/subscription` returned a documented `rate_plan.id`.
        case subscription
        /// The subscription endpoint answered 404 with error code 1207 ("no zone subscription").
        /// Official note: "Zones on the Free plan normally have no zone subscription, so this returns 404 with error code 1207."
        /// https://developers.cloudflare.com/api/typescript/resources/zones/subresources/subscriptions/methods/get (checked 2026-12-24)
        case noSubscription
        /// Fallback: the deprecated zone `plan` object (`legacy_id` / `name`).
        case legacyPlan
        /// Nothing usable. Treated as "unknown", never as Free.
        case unknown
    }

    public let tier: PlanTier
    public let source: Source
    public let ratePlanId: String?
    public let publicName: String?

    public init(tier: PlanTier, source: Source, ratePlanId: String? = nil, publicName: String? = nil) {
        self.tier = tier
        self.source = source
        self.ratePlanId = ratePlanId
        self.publicName = publicName
    }

    public static let unknown = ZonePlanInfo(tier: .unknown, source: .unknown)

    /// Pure resolution rule, unit tested.
    ///
    /// 1. A documented subscription `rate_plan.id` wins.
    /// 2. 404 + 1207 means "no subscription"; the legacy plan is used if it is recognisable.
    ///    With no legacy plan information at all the zone is treated as Free (the official
    ///    note says Free zones normally have none); a legacy plan that names an unrecognised
    ///    tier stays `unknown` rather than being demoted to Free.
    /// 3. Anything else (request failed, undocumented rate plan) falls back to the legacy plan,
    ///    and finally to `unknown`.
    public static func resolve(lookup: ZoneSubscriptionLookup, fallbackPlan: ZonePlan?) -> ZonePlanInfo {
        let legacyTier = fallbackPlan?.planTier ?? .unknown
        switch lookup {
        case let .found(ratePlanId, publicName):
            let tier = PlanTier.fromRatePlanId(ratePlanId)
            if tier.isKnown {
                return ZonePlanInfo(tier: tier, source: .subscription, ratePlanId: ratePlanId, publicName: publicName)
            }
            if legacyTier.isKnown {
                return ZonePlanInfo(tier: legacyTier, source: .legacyPlan, ratePlanId: ratePlanId, publicName: publicName)
            }
            return ZonePlanInfo(tier: .unknown, source: .unknown, ratePlanId: ratePlanId, publicName: publicName)
        case .noSubscription:
            if legacyTier.isKnown {
                return ZonePlanInfo(tier: legacyTier, source: .legacyPlan)
            }
            // A legacy plan object that names something we cannot map (Lite, a
            // partner variant, …) is evidence of a plan we do not understand,
            // not evidence of Free: stay unknown so nothing is blocked locally.
            let hasUnrecognisedLegacy = [fallbackPlan?.legacyId, fallbackPlan?.name]
                .contains { $0?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            if hasUnrecognisedLegacy {
                return .unknown
            }
            return ZonePlanInfo(tier: .free, source: .noSubscription)
        case .unavailable:
            if legacyTier.isKnown {
                return ZonePlanInfo(tier: legacyTier, source: .legacyPlan)
            }
            return .unknown
        }
    }
}

// MARK: - ZoneSubscriptionLookup

/// Outcome of `GET /zones/{zone_id}/subscription`.
public enum ZoneSubscriptionLookup: Equatable, Sendable {
    case found(ratePlanId: String?, publicName: String?)
    case noSubscription
    case unavailable

    /// Parses a raw subscription response. Pure, unit tested.
    public static func parse(data: Data, statusCode: Int) -> ZoneSubscriptionLookup {
        struct ErrorItem: Decodable {
            let code: Int?
        }
        struct RatePlan: Decodable {
            let id: String?
            let publicName: String?

            enum CodingKeys: String, CodingKey {
                case id
                case publicName = "public_name"
            }
        }
        struct Subscription: Decodable {
            let ratePlan: RatePlan?

            enum CodingKeys: String, CodingKey {
                case ratePlan = "rate_plan"
            }
        }
        struct Envelope: Decodable {
            let success: Bool?
            let errors: [ErrorItem]?
            let result: Subscription?
        }

        let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        let errorCodes = envelope?.errors?.compactMap(\.code) ?? []
        if statusCode == 404 && errorCodes.contains(1207) {
            return .noSubscription
        }
        guard (200 ... 299).contains(statusCode), let envelope, envelope.success != false else {
            return .unavailable
        }
        guard let ratePlan = envelope.result?.ratePlan else {
            return .unavailable
        }
        return .found(ratePlanId: ratePlan.id, publicName: ratePlan.publicName)
    }
}
