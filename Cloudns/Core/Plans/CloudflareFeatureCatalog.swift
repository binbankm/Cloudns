import Foundation

// MARK: - CloudflareFeature

/// Zone-level Cloudflare features whose plan availability is officially documented.
/// Single source of truth: goals/cloudns-app-review-and-fixes/files/audits/cloudns-plan-matrix.md
/// (checked 2026-12-24). Items the docs do not state are intentionally absent: the app does not
/// block them locally and lets the Cloudflare API decide.
public enum CloudflareFeature: String, CaseIterable, Sendable {
    case polish
    case enhancedHTTP2Prioritization
    case http2Customization
    case originErrorPagePassThru
    case customCertificates
    case tieredCacheSmartTopology
    case botFightMode
    case emailObfuscation
    case hotlinkProtection
    case cachePurge
    case snippets
    case loadBalancing
    case wafCustomRules
    case wafFreeManagedRuleset
    case wafManagedRuleset
    case wafRegex
    case wafLogAction
    case rateLimitingRules
    case ipAccessCountryBlock
    case transformRules
    case cacheRules
    case singleRedirects
    case dnsRecords
    case originRules
    case originRulesHostOverride
    case configurationRules
    case compressionRules
    case customErrorRules
    case dnsFlattenAllCNAMEs
    case healthChecks
    case healthCheckAllRegions
    case pageShieldScripts
    case pageShieldConnections
    case pageShieldCookies
    case pageShieldPolicies
    case customHostnames
    case logpush
}

// MARK: - Availability

public enum FeatureAvailability: Equatable, Sendable {
    /// Available on every zone plan.
    case allPlans
    /// Available from this plan upward.
    case minimum(PlanTier)
    /// Paid add-on purchased separately from the zone plan.
    case paidAddOn
}

/// What the UI should say for a feature on a specific zone.
public enum FeatureStatus: Equatable, Sendable {
    case available
    case requiresUpgrade(PlanTier)
    case requiresAddOn
    /// Plan unknown: show the requirement but do not block.
    case requirementUnverified(PlanTier)
}

public struct FeatureSpec: Equatable, Sendable {
    public let availability: FeatureAvailability
    /// Per-plan quota. Missing key = not documented (do not enforce).
    public let quota: [PlanTier: Int]
    public let sourceURL: String
    public let checkedOn: String
}

// MARK: - Catalog

public enum CloudflareFeatureCatalog {
    private static let checked = "2026-12-24"

    public static func spec(_ feature: CloudflareFeature) -> FeatureSpec {
        switch feature {
        case .polish:
            // Polish: Free No, Pro/Business/Ent Yes. Updated 2026-08-14.
            return FeatureSpec(availability: .minimum(.pro), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/images/polish", checkedOn: checked)
        case .enhancedHTTP2Prioritization:
            // Enhanced HTTP/2 Prioritization: Pro and above. Updated 2026-08-14 (official summary).
            return FeatureSpec(availability: .minimum(.pro), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/speed/optimization/protocol/enhanced-http2-prioritization/",
                               checkedOn: checked)
        case .http2Customization:
            // HTTP/2 availability table: Free "Can customize: No"; "Domains on Free plans cannot disable" it. Updated 2026-08-14.
            return FeatureSpec(availability: .minimum(.pro), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/speed/optimization/protocol/http2", checkedOn: checked)
        case .originErrorPagePassThru:
            // API field: "limited to Enterprise Zones"; Custom Errors page updated 2026-12-21.
            return FeatureSpec(availability: .minimum(.enterprise), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/rules/custom-errors/", checkedOn: checked)
        case .customCertificates:
            // Business: 5 Modern + 1 Legacy; Enterprise same, more purchasable. Updated 2026-09-10.
            return FeatureSpec(availability: .minimum(.business), quota: [.free: 0, .pro: 0, .business: 5],
                               sourceURL: "https://developers.cloudflare.com/ssl/edge-certificates/custom-certificates", checkedOn: checked)
        case .tieredCacheSmartTopology:
            // Smart Topology: Free/Pro/Business/Enterprise all "Yes" (Cache docs, Tiered Cache > Availability).
            // Read/written through `cache/tiered_cache_smart_topology_enable`, not `argo/tiered_caching`
            // (the latter reported editable=false on lbyan's Free zones, 2026-12-25).
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/cache/how-to/tiered-cache/", checkedOn: checked)
        case .botFightMode:
            // Bot Fight Mode on Free; Pro+ get Super Bot Fight Mode. Updated 2026-11-12.
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/feature-interoperability", checkedOn: checked)
        case .emailObfuscation, .hotlinkProtection:
            // Scrape Shield on all plans (WAF overview, page shows no date).
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/", checkedOn: checked)
        case .cachePurge:
            // All purge methods on all plans. Updated 2026-09-29.
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/cache/how-to/purge-cache", checkedOn: checked)
        case .snippets:
            // GA 2025-04-09 for Pro/Business/Ent; limits 25/50/300 from the 2025-02 "Increased Cloudflare Rules limits" changelog.
            return FeatureSpec(availability: .minimum(.pro), quota: [.free: 0, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/snippets/", checkedOn: checked)
        case .loadBalancing:
            // "Load balancing is an add-on for your account". Updated 2026-04-16.
            return FeatureSpec(availability: .paidAddOn, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/load-balancing/get-started/enable-load-balancing",
                               checkedOn: checked)
        case .wafCustomRules:
            // Custom rules 5/20/100/1000. Updated 2026-10-16.
            return FeatureSpec(availability: .allPlans, quota: [.free: 5, .pro: 20, .business: 100, .enterprise: 1000],
                               sourceURL: "https://developers.cloudflare.com/waf/custom-rules/", checkedOn: checked)
        case .wafFreeManagedRuleset:
            // "Free Managed Ruleset: Yes" on all plans; deployed by default on Free. Updated 2026-09-08.
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/managed-rules/", checkedOn: checked)
        case .wafManagedRuleset:
            // "Cloudflare Managed Ruleset: Free No, Pro/Business/Enterprise Yes". Updated 2026-09-08.
            return FeatureSpec(availability: .minimum(.pro), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/managed-rules/", checkedOn: checked)
        case .wafRegex:
            return FeatureSpec(availability: .minimum(.business), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/custom-rules/", checkedOn: checked)
        case .wafLogAction:
            // Log action in custom rules: Enterprise only. Updated 2026-10-16.
            return FeatureSpec(availability: .minimum(.enterprise), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/custom-rules/", checkedOn: checked)
        case .rateLimitingRules:
            // Rules 1/2/5; Enterprise "per contract" (not enforced). Updated 2026-12-18.
            return FeatureSpec(availability: .allPlans, quota: [.free: 1, .pro: 2, .business: 5],
                               sourceURL: "https://developers.cloudflare.com/waf/rate-limiting-rules/", checkedOn: checked)
        case .ipAccessCountryBlock:
            // "Block by country is only available on Enterprise plans". Updated 2026-08-14.
            return FeatureSpec(availability: .minimum(.enterprise), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/waf/tools/ip-access-rules", checkedOn: checked)
        case .transformRules:
            // "Active Transform Rules" 10/25/50/300. Updated 2026-12-18.
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/transform/", checkedOn: checked)
        case .cacheRules:
            // Cache Rules 10/25/50/300. Updated 2026-08-14 (official summary).
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/cache/how-to/cache-rules/", checkedOn: checked)
        case .singleRedirects:
            // Single Redirects 10/25/50/300, per zone. Updated 2026-11-27.
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/url-forwarding/", checkedOn: checked)
        case .dnsRecords:
            // Free: 1,000 (zones created before 2024-09-01) or 200; Pro/Business 3,500; Enterprise account-based.
            // Free value depends on the zone creation date, see `dnsRecordQuota(tier:zoneCreatedOn:)`.
            return FeatureSpec(availability: .allPlans, quota: [.pro: 3500, .business: 3500],
                               sourceURL: "https://developers.cloudflare.com/dns/manage-dns-records/", checkedOn: checked)
        case .originRules:
            // Origin Rules: all plans, 10/25/50/300 rules. Updated 2026-11-27.
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/origin-rules/", checkedOn: checked)
        case .originRulesHostOverride:
            // Origin Rules availability: Host header, SNI and DNS record overrides "No" on Free/Pro/Business, "Yes" on Enterprise;
            // destination port override on all plans. Updated 2026-11-27.
            return FeatureSpec(availability: .minimum(.enterprise), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/rules/origin-rules/", checkedOn: checked)
        case .configurationRules:
            // Configuration Rules: all plans, 10/25/50/300 rules. Updated 2026-08-14.
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/configuration-rules/", checkedOn: checked)
        case .compressionRules:
            // Compression Rules: "available in all Cloudflare plans", 10/25/50/300 rules. Updated 2026-08-14.
            return FeatureSpec(availability: .allPlans, quota: [.free: 10, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/compression-rules/", checkedOn: checked)
        case .customErrorRules:
            // Custom Errors: "available to all paid plans"; rules 0/25/50/300. Updated 2026-12-21.
            return FeatureSpec(availability: .minimum(.pro), quota: [.free: 0, .pro: 25, .business: 50, .enterprise: 300],
                               sourceURL: "https://developers.cloudflare.com/rules/custom-errors/", checkedOn: checked)
        case .dnsFlattenAllCNAMEs:
            // "For zones on paid plans, you can choose to flatten all CNAME records." Updated 2026-04-16.
            return FeatureSpec(availability: .minimum(.pro), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/dns/cname-flattening/set-up-cname-flattening/", checkedOn: checked)
        case .healthChecks:
            // Health Checks availability: Free No (0), Pro 10, Business 50, Enterprise 1,000.
            return FeatureSpec(availability: .minimum(.pro), quota: [.free: 0, .pro: 10, .business: 50, .enterprise: 1000],
                               sourceURL: "https://developers.cloudflare.com/health-checks/", checkedOn: checked)
        case .healthCheckAllRegions:
            // API CheckRegion: "ALL_REGIONS: all regions (BUSINESS and ENTERPRISE customers only)".
            return FeatureSpec(availability: .minimum(.business), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/api/resources/healthchecks/", checkedOn: checked)
        case .pageShieldScripts:
            // Client-side security: script monitoring Yes on every plan.
            return FeatureSpec(availability: .allPlans, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/client-side-security/", checkedOn: checked)
        case .pageShieldConnections, .pageShieldCookies:
            // Connection and cookie monitoring: No on Free/Pro, Yes from Business.
            return FeatureSpec(availability: .minimum(.business), quota: [:],
                               sourceURL: "https://developers.cloudflare.com/client-side-security/", checkedOn: checked)
        case .pageShieldPolicies:
            // Content security rules: 0 on Free/Pro/Business/Enterprise, 5 with Client-Side Security Advanced.
            return FeatureSpec(availability: .paidAddOn, quota: [.free: 0, .pro: 0, .business: 0, .enterprise: 0],
                               sourceURL: "https://developers.cloudflare.com/client-side-security/", checkedOn: checked)
        case .customHostnames:
            // Cloudflare for SaaS is enabled per zone with a payment method; the first 100
            // custom hostnames are included, then billed per hostname. Not a plan-tier gate.
            return FeatureSpec(availability: .paidAddOn, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/cloudflare-for-platforms/cloudflare-for-saas/",
                               checkedOn: checked)
        case .logpush:
            // Logpush is billed by usage on top of the zone plan, not included by tier.
            return FeatureSpec(availability: .paidAddOn, quota: [:],
                               sourceURL: "https://developers.cloudflare.com/logs/logpush/", checkedOn: checked)
        }
    }

    // MARK: Availability

    public static func status(_ feature: CloudflareFeature, tier: PlanTier) -> FeatureStatus {
        switch spec(feature).availability {
        case .allPlans:
            return .available
        case .paidAddOn:
            return .requiresAddOn
        case .minimum(let required):
            guard let allowed = tier.isAtLeast(required) else {
                return .requirementUnverified(required)
            }
            return allowed ? .available : .requiresUpgrade(required)
        }
    }

    /// `true` only when the plan is known and documented as not allowed.
    public static func isBlocked(_ feature: CloudflareFeature, tier: PlanTier) -> Bool {
        if case .requiresUpgrade = status(feature, tier: tier) { return true }
        return false
    }

    // MARK: Quotas

    /// Documented quota for a known plan; `nil` when the plan is unknown or the docs give no number.
    public static func quota(_ feature: CloudflareFeature, tier: PlanTier) -> Int? {
        guard tier.isKnown else { return nil }
        return spec(feature).quota[tier]
    }

    /// DNS record quota. Free zones created before 2024-09-01 keep 1,000, newer ones get 200.
    /// Returns `nil` (unknown) for Enterprise, unknown plans, or Free with no creation date.
    public static func dnsRecordQuota(tier: PlanTier, zoneCreatedOn: Date?) -> Int? {
        switch tier {
        case .free:
            guard let created = zoneCreatedOn else { return nil }
            return created < dnsQuotaCutoff ? 1000 : 200
        case .pro, .business:
            return 3500
        case .enterprise, .unknown:
            return nil
        }
    }

    /// Same as above, parsing Cloudflare's ISO 8601 `created_on` string (with or without fractional seconds).
    public static func dnsRecordQuota(tier: PlanTier, zoneCreatedOn: String?) -> Int? {
        dnsRecordQuota(tier: tier, zoneCreatedOn: parseISO8601(zoneCreatedOn))
    }

    static func parseISO8601(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    /// 2024-09-01T00:00:00Z
    static let dnsQuotaCutoff = Date(timeIntervalSince1970: 1_725_148_800)

    // MARK: Option limits

    /// Longest rate-limiting counting period in seconds. Source: waf/rate-limiting-rules (updated 2026-12-18).
    /// Free 10 s only, Pro up to 1 min, Business up to 10 min, Enterprise up to 65,535 s.
    public static func maxRateLimitPeriod(tier: PlanTier) -> Int? {
        switch tier {
        case .free: return 10
        case .pro: return 60
        case .business: return 600
        case .enterprise: return 65_535
        case .unknown: return nil
        }
    }

    /// Longest rate-limiting mitigation timeout in seconds. Same source.
    /// Free 10 s only, Pro up to 1 h, Business and Enterprise up to 1 day.
    public static func maxRateLimitTimeout(tier: PlanTier) -> Int? {
        switch tier {
        case .free: return 10
        case .pro: return 3600
        case .business, .enterprise: return 86_400
        case .unknown: return nil
        }
    }

    /// Filters option values by a maximum. Unknown maximum keeps every option (API decides).
    public static func filterOptions(_ options: [Int], max: Int?) -> [Int] {
        guard let max else { return options }
        return options.filter { $0 <= max }
    }

    /// Minimum Edge TTL (seconds) for Cache Rules.
    /// Guide (cache/how-to/edge-browser-cache-ttl, updated 2026-08-14): Free 2 h, Pro 1 h, Business 1 s, Enterprise 1 s.
    /// Conflict: the API settings page lists edge_cache_ttl minimum 1800 s for Business. The more conservative
    /// value (1800 s) is used for Business so the app never offers a value one source says is rejected.
    /// Live API note (Free zone, 2026-12-25): a cache rule with `edge_ttl.default = 3600` was accepted (HTTP 200).
    /// The API accepting it does not prove the edge honours it, so the documented Free minimum (7200 s) is kept.
    public static func minimumEdgeTTL(tier: PlanTier) -> Int? {
        switch tier {
        case .free: return 7200
        case .pro: return 3600
        case .business: return 1800
        case .enterprise: return 1
        case .unknown: return nil
        }
    }

    /// WAF custom rule actions allowed on a plan. Log is Enterprise-only; unknown plans keep every action.
    public static func allowedWAFActions(_ actions: [String], tier: PlanTier) -> [String] {
        guard isBlocked(.wafLogAction, tier: tier) else { return actions }
        return actions.filter { $0 != "log" }
    }

    /// IP Access rule modes allowed for a target. Only `block` on `country` is restricted (Enterprise only);
    /// allow and challenge actions stay available on every plan.
    public static func allowedIPAccessModes(_ modes: [String], target: String, tier: PlanTier) -> [String] {
        guard target == "country", isBlocked(.ipAccessCountryBlock, tier: tier) else { return modes }
        return modes.filter { $0 != "block" }
    }

    /// Maps a zone setting id to the catalog feature that documents its plan restriction.
    public static func feature(forSetting settingId: String) -> CloudflareFeature? {
        switch settingId {
        case "polish", "webp": return .polish
        case "h2_prioritization": return .enhancedHTTP2Prioritization
        case "http2": return .http2Customization
        case "origin_error_page_pass_thru": return .originErrorPagePassThru
        case "tiered_cache_smart_topology_enable": return .tieredCacheSmartTopology
        default: return nil
        }
    }
}
