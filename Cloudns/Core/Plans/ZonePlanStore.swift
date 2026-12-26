import Combine
import Foundation
import SwiftUI

// MARK: - SettingLock

/// Why a zone setting cannot be changed on the current plan.
public struct SettingLock: Equatable, Sendable {
    public let tier: PlanTier

    public var message: String {
        String(localized: "Not editable on the current plan (\(tier.displayName))")
    }
}

// MARK: - ZonePlanStore

/// Shared per-zone cache of plan tier and setting editability.
///
/// Views only know a `zoneId`, so they read the plan from here instead of changing every initializer.
/// The cache expires after `ttl` seconds and can be refreshed explicitly (pull to refresh in ZoneDetailView).
@MainActor
final class ZonePlanStore: ObservableObject {
    static let shared = ZonePlanStore()

    @Published private(set) var plans: [String: ZonePlanInfo] = [:]
    @Published private(set) var editability: [String: [String: Bool]] = [:]

    let ttl: TimeInterval
    private let service: ZonePlanServiceProtocol
    private var zones: [String: Zone] = [:]
    private var fetchedAt: [String: Date] = [:]
    private var inFlight: [String: Task<Void, Never>] = [:]

    init(service: ZonePlanServiceProtocol = ZonePlanService.shared, ttl: TimeInterval = 600) {
        self.service = service
        self.ttl = ttl
    }

    // MARK: Zone snapshots

    /// Records the zone object so its deprecated `plan` can serve as a fallback
    /// and its creation date can be used for the DNS record quota.
    func register(_ zone: Zone) {
        zones[zone.id] = zone
        if plans[zone.id] == nil, zone.planTier.isKnown {
            plans[zone.id] = ZonePlanInfo(tier: zone.planTier, source: .legacyPlan)
        }
    }

    func zone(for zoneId: String) -> Zone? {
        zones[zoneId]
    }

    // MARK: Reads

    func plan(for zoneId: String) -> ZonePlanInfo {
        plans[zoneId] ?? .unknown
    }

    func tier(for zoneId: String) -> PlanTier {
        plan(for: zoneId).tier
    }

    /// `editable` from the Cloudflare API, or `nil` when not reported.
    func editable(_ settingId: String, zoneId: String) -> Bool? {
        editability[zoneId]?[settingId]
    }

    /// The API `editable` flag decides first. Only when it is missing does the documented
    /// catalog decide, and only for a known plan.
    func settingLock(_ settingId: String, zoneId: String) -> SettingLock? {
        let tier = tier(for: zoneId)
        if let editable = editable(settingId, zoneId: zoneId) {
            return editable ? nil : SettingLock(tier: tier)
        }
        if let feature = CloudflareFeatureCatalog.feature(forSetting: settingId),
           CloudflareFeatureCatalog.isBlocked(feature, tier: tier) {
            return SettingLock(tier: tier)
        }
        return nil
    }

    /// Records the `editable` flag returned by an individual setting read.
    func recordEditable(_ settingId: String, zoneId: String, editable: Bool) {
        guard editability[zoneId]?[settingId] != editable else { return }
        editability[zoneId, default: [:]][settingId] = editable
    }

    // MARK: Loading

    func ensureLoaded(zoneId: String) async {
        if let last = fetchedAt[zoneId], Date().timeIntervalSince(last) < ttl {
            return
        }
        await refresh(zoneId: zoneId)
    }

    func refresh(zoneId: String) async {
        if let task = inFlight[zoneId] {
            await task.value
            return
        }
        let task = Task { [service] in
            async let lookup = service.fetchSubscription(zoneId: zoneId)
            async let editableMap = try? service.fetchSettingEditability(zoneId: zoneId)
            let (subscription, settings) = await (lookup, editableMap)
            self.apply(zoneId: zoneId, lookup: subscription, editable: settings)
        }
        inFlight[zoneId] = task
        await task.value
        inFlight[zoneId] = nil
    }

    private func apply(zoneId: String, lookup: ZoneSubscriptionLookup, editable: [String: Bool]?) {
        plans[zoneId] = ZonePlanInfo.resolve(lookup: lookup, fallbackPlan: zones[zoneId]?.plan)
        if let editable {
            // Merge: settings read one by one (outside the bulk list) keep their recorded flag.
            editability[zoneId, default: [:]].merge(editable) { _, new in new }
        }
        fetchedAt[zoneId] = Date()
    }
}
