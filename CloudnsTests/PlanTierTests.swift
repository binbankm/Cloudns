@testable import Cloudns
import Foundation
import Testing

// MARK: - Plan detection

@Suite("Plan Tier Detection Tests")
struct PlanTierDetectionTests {
    @Test("Documented rate plan IDs map to tiers, undocumented ones are unknown")
    func testRatePlanMapping() {
        #expect(PlanTier.fromRatePlanId("free") == .free)
        #expect(PlanTier.fromRatePlanId("partners_free") == .free)
        #expect(PlanTier.fromRatePlanId("pro") == .pro)
        #expect(PlanTier.fromRatePlanId("pro_plus") == .pro)
        #expect(PlanTier.fromRatePlanId("CF_PRO_20_20") == .pro)
        #expect(PlanTier.fromRatePlanId("business") == .business)
        #expect(PlanTier.fromRatePlanId("PARTNERS_BIZ") == .business)
        #expect(PlanTier.fromRatePlanId("enterprise") == .enterprise)
        #expect(PlanTier.fromRatePlanId("partners_ent") == .enterprise)
        #expect(PlanTier.fromRatePlanId("lite") == .unknown)
        #expect(PlanTier.fromRatePlanId("something_new") == .unknown)
        #expect(PlanTier.fromRatePlanId(nil) == .unknown)
        #expect(PlanTier.fromRatePlanId("  ") == .unknown)
    }

    @Test("Legacy plan never defaults to Free and displayName agrees with planTier")
    func testLegacyPlanFallback() {
        #expect(ZonePlan(name: "Free Website").planTier == .free)
        #expect(ZonePlan(name: "Pro Plan").planTier == .pro)
        #expect(ZonePlan(name: "Business Website").planTier == .business)
        #expect(ZonePlan(name: "Enterprise Website").planTier == .enterprise)
        #expect(ZonePlan(name: "Pro Plan", legacyId: "business").planTier == .business)
        // Substrings must not match: "Product" is not "Pro", "Freedom" is not "Free".
        #expect(ZonePlan(name: "Product Bundle").planTier == .unknown)
        #expect(ZonePlan(name: "Freedom").planTier == .unknown)
        #expect(ZonePlan().planTier == .unknown)
        #expect(ZonePlan(name: "Mystery Plan").displayName == "Mystery Plan")
        #expect(ZonePlan(name: "Pro Plan").displayName == "Pro")
        #expect(Zone(id: "z", name: "example.com").planTier == .unknown)
    }

    @Test("Subscription response parsing")
    func testSubscriptionParsing() throws {
        let found = try #require("""
        {"success":true,"errors":[],"result":{"id":"abc","rate_plan":{"id":"business","public_name":"Business Plan"}}}
        """.data(using: .utf8))
        #expect(ZoneSubscriptionLookup.parse(data: found, statusCode: 200) == .found(ratePlanId: "business", publicName: "Business Plan"))

        let none = try #require("""
        {"success":false,"errors":[{"code":1207,"message":"No subscription"}],"result":null}
        """.data(using: .utf8))
        #expect(ZoneSubscriptionLookup.parse(data: none, statusCode: 404) == .noSubscription)

        let forbidden = try #require("""
        {"success":false,"errors":[{"code":10000,"message":"Authentication error"}]}
        """.data(using: .utf8))
        #expect(ZoneSubscriptionLookup.parse(data: forbidden, statusCode: 403) == .unavailable)
        #expect(ZoneSubscriptionLookup.parse(data: Data(), statusCode: 500) == .unavailable)
    }

    @Test("Plan resolution: subscription, no subscription, fallback and unknown")
    func testPlanResolution() {
        let pro = ZonePlanInfo.resolve(lookup: .found(ratePlanId: "pro", publicName: "Pro Plan"), fallbackPlan: nil)
        #expect(pro.tier == .pro)
        #expect(pro.source == .subscription)

        let noSub = ZonePlanInfo.resolve(lookup: .noSubscription, fallbackPlan: nil)
        #expect(noSub.tier == .free)
        #expect(noSub.source == .noSubscription)

        let fallback = ZonePlanInfo.resolve(lookup: .unavailable, fallbackPlan: ZonePlan(name: "Business Website"))
        #expect(fallback.tier == .business)
        #expect(fallback.source == .legacyPlan)

        let unknown = ZonePlanInfo.resolve(lookup: .unavailable, fallbackPlan: ZonePlan(name: "Something"))
        #expect(unknown.tier == .unknown)
        #expect(unknown.source == .unknown)

        let lite = ZonePlanInfo.resolve(lookup: .found(ratePlanId: "lite", publicName: nil), fallbackPlan: nil)
        #expect(lite.tier == .unknown)
        #expect(lite.ratePlanId == "lite")
    }
}

// MARK: - Catalog

@Suite("Cloudflare Feature Catalog Tests")
struct CloudflareFeatureCatalogTests {
    @Test("Every catalog entry has an official source URL and check date")
    func testSources() {
        for feature in CloudflareFeature.allCases {
            let spec = CloudflareFeatureCatalog.spec(feature)
            #expect(spec.sourceURL.hasPrefix("https://developers.cloudflare.com/"))
            #expect(spec.checkedOn == "2026-12-24")
        }
    }

    @Test("Availability lookup by plan, unknown plans are never blocked")
    func testAvailability() {
        #expect(CloudflareFeatureCatalog.status(.polish, tier: .free) == .requiresUpgrade(.pro))
        #expect(CloudflareFeatureCatalog.status(.polish, tier: .pro) == .available)
        #expect(CloudflareFeatureCatalog.status(.polish, tier: .unknown) == .requirementUnverified(.pro))
        #expect(CloudflareFeatureCatalog.status(.originErrorPagePassThru, tier: .business) == .requiresUpgrade(.enterprise))
        #expect(CloudflareFeatureCatalog.status(.loadBalancing, tier: .enterprise) == .requiresAddOn)
        #expect(CloudflareFeatureCatalog.status(.cachePurge, tier: .free) == .available)
        #expect(CloudflareFeatureCatalog.isBlocked(.snippets, tier: .free))
        #expect(!CloudflareFeatureCatalog.isBlocked(.snippets, tier: .unknown))
        #expect(CloudflareFeatureCatalog.feature(forSetting: "h2_prioritization") == .enhancedHTTP2Prioritization)
        #expect(CloudflareFeatureCatalog.feature(forSetting: "rocket_loader") == nil)
    }

    @Test("Quotas per plan")
    func testQuotas() {
        #expect(CloudflareFeatureCatalog.quota(.wafCustomRules, tier: .free) == 5)
        #expect(CloudflareFeatureCatalog.quota(.wafCustomRules, tier: .enterprise) == 1000)
        #expect(CloudflareFeatureCatalog.quota(.rateLimitingRules, tier: .business) == 5)
        #expect(CloudflareFeatureCatalog.quota(.rateLimitingRules, tier: .enterprise) == nil)
        #expect(CloudflareFeatureCatalog.quota(.cacheRules, tier: .pro) == 25)
        #expect(CloudflareFeatureCatalog.quota(.singleRedirects, tier: .business) == 50)
        #expect(CloudflareFeatureCatalog.quota(.snippets, tier: .free) == 0)
        #expect(CloudflareFeatureCatalog.quota(.transformRules, tier: .unknown) == nil)
    }

    @Test("DNS record quota depends on plan and zone creation date")
    func testDNSQuota() {
        let old = "2023-05-01T10:00:00.123456Z"
        let new = "2025-01-01T00:00:00Z"
        #expect(CloudflareFeatureCatalog.dnsRecordQuota(tier: .free, zoneCreatedOn: old) == 1000)
        #expect(CloudflareFeatureCatalog.dnsRecordQuota(tier: .free, zoneCreatedOn: new) == 200)
        #expect(CloudflareFeatureCatalog.dnsRecordQuota(tier: .free, zoneCreatedOn: nil as String?) == nil)
        #expect(CloudflareFeatureCatalog.dnsRecordQuota(tier: .pro, zoneCreatedOn: nil as String?) == 3500)
        #expect(CloudflareFeatureCatalog.dnsRecordQuota(tier: .enterprise, zoneCreatedOn: old) == nil)
    }
}

// MARK: - Quota math

@Suite("Quota Usage Tests")
struct QuotaUsageTests {
    @Test("Used / limit math")
    func testQuotaMath() {
        let half = QuotaUsage(used: 5, limit: 10)
        #expect(!half.isFull)
        #expect(half.remaining == 5)
        #expect(half.fraction == 0.5)

        let full = QuotaUsage(used: 10, limit: 10)
        #expect(full.isFull)
        #expect(full.remaining == 0)

        let over = QuotaUsage(used: 12, limit: 10)
        #expect(over.isFull)
        #expect(over.fraction == 1)

        let zero = QuotaUsage(used: 0, limit: 0)
        #expect(zero.isFull)
        #expect(zero.fraction == 1)

        let unknown = QuotaUsage(used: 42, limit: nil)
        #expect(!unknown.isFull)
        #expect(unknown.remaining == nil)
        #expect(unknown.fraction == nil)
    }
}

// MARK: - Option filtering

@Suite("Plan Option Filtering Tests")
struct PlanOptionFilteringTests {
    @Test("Rate limiting periods and timeouts follow the plan")
    func testRateLimitOptions() {
        let periods = [10, 60, 120, 300, 600, 3600]
        #expect(CloudflareFeatureCatalog.filterOptions(periods, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: .free)) == [10])
        #expect(CloudflareFeatureCatalog.filterOptions(periods, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: .pro)) == [10, 60])
        #expect(CloudflareFeatureCatalog.filterOptions(periods, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: .business)) == [10, 60, 120, 300, 600])
        #expect(CloudflareFeatureCatalog.filterOptions(periods, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: .enterprise)) == periods)
        #expect(CloudflareFeatureCatalog.filterOptions(periods, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: .unknown)) == periods)

        let timeouts = [10, 60, 600, 3600, 86_400]
        #expect(CloudflareFeatureCatalog.filterOptions(timeouts, max: CloudflareFeatureCatalog.maxRateLimitTimeout(tier: .free)) == [10])
        #expect(CloudflareFeatureCatalog.filterOptions(timeouts, max: CloudflareFeatureCatalog.maxRateLimitTimeout(tier: .pro)) == [10, 60, 600, 3600])
        #expect(CloudflareFeatureCatalog.filterOptions(timeouts, max: CloudflareFeatureCatalog.maxRateLimitTimeout(tier: .business)) == timeouts)
    }

    @Test("WAF Log action is Enterprise-only; unknown plans keep it")
    func testWAFActions() {
        let actions = ["block", "managed_challenge", "log", "skip"]
        #expect(CloudflareFeatureCatalog.allowedWAFActions(actions, tier: .business) == ["block", "managed_challenge", "skip"])
        #expect(CloudflareFeatureCatalog.allowedWAFActions(actions, tier: .enterprise) == actions)
        #expect(CloudflareFeatureCatalog.allowedWAFActions(actions, tier: .unknown) == actions)
    }

    @Test("IP Access: only Block on country is restricted below Enterprise")
    func testIPAccessModes() {
        let modes = ["block", "managed_challenge", "js_challenge", "challenge", "whitelist"]
        #expect(CloudflareFeatureCatalog.allowedIPAccessModes(modes, target: "country", tier: .pro) == ["managed_challenge", "js_challenge", "challenge", "whitelist"])
        #expect(CloudflareFeatureCatalog.allowedIPAccessModes(modes, target: "ip", tier: .free) == modes)
        #expect(CloudflareFeatureCatalog.allowedIPAccessModes(modes, target: "country", tier: .enterprise) == modes)
        #expect(CloudflareFeatureCatalog.allowedIPAccessModes(modes, target: "country", tier: .unknown) == modes)
    }

    @Test("Edge TTL minimum per plan uses the conservative Business value")
    func testEdgeTTLMinimum() {
        #expect(CloudflareFeatureCatalog.minimumEdgeTTL(tier: .free) == 7200)
        #expect(CloudflareFeatureCatalog.minimumEdgeTTL(tier: .pro) == 3600)
        #expect(CloudflareFeatureCatalog.minimumEdgeTTL(tier: .business) == 1800)
        #expect(CloudflareFeatureCatalog.minimumEdgeTTL(tier: .enterprise) == 1)
        #expect(CloudflareFeatureCatalog.minimumEdgeTTL(tier: .unknown) == nil)
    }

    @Test("Plan restriction error heuristic")
    func testPlanErrorTranslator() {
        #expect(PlanErrorTranslator.isPlanRestriction("'zone' is not entitled to use the phase (Code 20120)"))
        #expect(PlanErrorTranslator.isPlanRestriction("exceeded the maximum number of rules in the phase"))
        #expect(!PlanErrorTranslator.isPlanRestriction("Record already exists (Code 81057)"))
        #expect(!PlanErrorTranslator.isPlanRestriction(nil))
        #expect(LoadBalancingAvailability.looksNotSubscribed("Load Balancing is not enabled for this account"))
    }
}

// MARK: - Store

private struct StubPlanService: ZonePlanServiceProtocol {
    let lookup: ZoneSubscriptionLookup
    let editable: [String: Bool]

    func fetchSubscription(zoneId: String) async -> ZoneSubscriptionLookup { lookup }
    func fetchSettingEditability(zoneId: String) async throws -> [String: Bool] { editable }
}

@Suite("Zone Plan Store Tests")
@MainActor
struct ZonePlanStoreTests {
    @Test("Store resolves plan, caches it and applies editable before the catalog")
    func testStore() async {
        let store = ZonePlanStore(
            service: StubPlanService(lookup: .noSubscription, editable: ["polish": false, "rocket_loader": true]),
            ttl: 600
        )
        #expect(store.tier(for: "z1") == .unknown)
        await store.refresh(zoneId: "z1")
        #expect(store.tier(for: "z1") == .free)
        #expect(store.plan(for: "z1").source == .noSubscription)
        // API editable=false wins.
        #expect(store.settingLock("polish", zoneId: "z1") == SettingLock(tier: .free))
        // API editable=true wins.
        #expect(store.settingLock("rocket_loader", zoneId: "z1") == nil)
        // Not reported by the API: the catalog decides for a known plan (HTTP/2 cannot be customised on Free).
        #expect(store.settingLock("http2", zoneId: "z1") == SettingLock(tier: .free))
        // Undocumented setting is not blocked.
        #expect(store.settingLock("websockets", zoneId: "z1") == nil)
    }

    @Test("Unknown plan blocks nothing")
    func testUnknownStore() async {
        let store = ZonePlanStore(service: StubPlanService(lookup: .unavailable, editable: [:]), ttl: 600)
        await store.refresh(zoneId: "z2")
        #expect(store.tier(for: "z2") == .unknown)
        #expect(store.settingLock("http2", zoneId: "z2") == nil)
        #expect(store.settingLock("polish", zoneId: "z2") == nil)
    }
}
