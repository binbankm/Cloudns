@testable import Cloudns
import Foundation
import Testing

// MARK: - Widget snapshot builder

/// The widgets only ever show what Cloudflare returned: unknown numbers stay `nil` (shown as "—").
@Suite("Widget Snapshot Builder Tests")
struct WidgetSnapshotBuilderTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Zone totals add up the hourly groups and give the cached share")
    func zoneTotals() throws {
        let totals = WidgetSnapshotBuilder.ZoneTotals(try Self.points([(1_000, 800, 5), (3_000, 2_200, 0)]))
        #expect(totals.requests == 4_000)
        #expect(totals.cachedRequests == 3_000)
        #expect(totals.threats == 5)
        #expect(totals.cachedRatio == 0.75)
    }

    @Test("No requests means an unknown cached share, not 0 % or 85 %")
    func zeroRequests() {
        #expect(WidgetSnapshotBuilder.ZoneTotals().cachedRatio == nil)
    }

    @Test("No threat counts from Cloudflare means unknown threats, not 0")
    func missingThreats() throws {
        let json = #"[{"dimensions": {}, "sum": {"requests": 5, "bytes": 1, "cachedRequests": 1, "cachedBytes": 0}}]"#
        let points = try JSONDecoder().decode([AnalyticsDataPoint].self, from: Data(json.utf8))
        #expect(WidgetSnapshotBuilder.ZoneTotals(points).threats == nil)
    }

    @Test("A zone without analytics has no numbers and an old date")
    func zoneWithoutAnalytics() {
        let zone = Zone(id: "z1", name: "example.com", plan: ZonePlan(name: "Pro Plan"))
        let snapshot = WidgetSnapshotBuilder.zone(zone, totals: nil, previous: nil, now: now)
        #expect(snapshot.plan == "Pro Plan")
        #expect(snapshot.requests24h == nil)
        #expect(snapshot.cachedRatio == nil)
        #expect(snapshot.lastUpdated == .distantPast)
    }

    @Test("A zone without a plan keeps it unknown")
    func zoneWithoutPlan() {
        let snapshot = WidgetSnapshotBuilder.zone(Zone(id: "z1", name: "example.com"), totals: nil, previous: nil, now: now)
        #expect(snapshot.plan == nil)
    }

    @Test("Earlier numbers are kept only for the same zone")
    func previousOnlyForSameZone() {
        let other = ZoneWidgetSnapshot(id: "z2", name: "other.com", status: "active", requests24h: 9, isProxied: true, lastUpdated: now)
        let snapshot = WidgetSnapshotBuilder.zone(Zone(id: "z1", name: "example.com"), totals: nil, previous: other, now: now)
        #expect(snapshot.requests24h == nil)
        #expect(snapshot.name == "example.com")
    }

    @Test("Fresh analytics move the date forward")
    func zoneWithAnalytics() {
        let totals = WidgetSnapshotBuilder.ZoneTotals(requests: 10, bytes: 20, cachedRequests: 5, threats: 1)
        let snapshot = WidgetSnapshotBuilder.zone(Zone(id: "z1", name: "example.com"), totals: totals, previous: nil, now: now)
        #expect(snapshot.requests24h == 10)
        #expect(snapshot.cachedRatio == 0.5)
        #expect(snapshot.lastUpdated == now)
    }

    @Test("A Worker without CPU data or requests has no CPU time or success rate")
    func workerUnknowns() throws {
        let items = try Self.workerItems(#"[{"dimensions": {}, "sum": {"requests": 0, "errors": 0}}]"#)
        let snapshot = WidgetSnapshotBuilder.worker(scriptName: "api", items: items, previous: nil, now: now)
        #expect(snapshot.requests24h == 0)
        #expect(snapshot.cpuTimeMs == nil)
        #expect(snapshot.successRate == nil)
    }

    @Test("Worker CPU time comes from microseconds and the success rate from errors")
    func workerValues() throws {
        let items = try Self.workerItems(#"""
        [{"dimensions": {}, "sum": {"requests": 1000, "errors": 10}, "quantiles": {"cpuTimeP50": 2400}}]
        """#)
        let snapshot = WidgetSnapshotBuilder.worker(scriptName: "api", items: items, previous: nil, now: now)
        #expect(snapshot.cpuTimeMs == 2.4)
        #expect(snapshot.successRate == 0.99)
        #expect(snapshot.lastUpdated == now)
    }

    @Test("Pages address and branch are Cloudflare's own, never guessed")
    func pagesFields() {
        let project = PagesProject(id: "p", name: "docs", subdomain: nil, productionBranch: nil)
        let snapshot = WidgetSnapshotBuilder.pages(project, items: nil, previous: nil, now: now)
        #expect(snapshot.subdomain == nil)
        #expect(snapshot.productionBranch == nil)
        #expect(snapshot.requests24h == nil)
        #expect(snapshot.lastUpdated == .distantPast)
    }

    @Test("The attention widget gets the dashboard's items in order, at most eight, with the full count")
    func attention() {
        let zones = (0 ..< 10).map { Zone(id: "z\($0)", name: "zone\($0).example", status: "pending") }
        let items = DashboardAttention.items(zones: zones, incidents: [])
        let snapshot = WidgetSnapshotBuilder.attention(items, now: now)
        #expect(snapshot.items.count == AttentionWidgetSnapshot.itemLimit)
        #expect(snapshot.totalCount == 10)
        #expect(snapshot.items.first?.kind == "pendingZone")
        #expect(snapshot.items.first?.title == "zone0.example")
        #expect(snapshot.lastUpdated == now)
    }

    @Test("The widget knows every attention kind the dashboard can produce")
    func attentionKindsMatch() throws {
        let widget = try String(
            contentsOf: SourceTree.root.appendingPathComponent("CloudnsWidgets/WidgetViews/AttentionWidgetView.swift"),
            encoding: .utf8
        )
        for kind in [DashboardAttentionItem.Kind.cloudflareIncident, .pendingZone, .pausedZone, .developmentMode,
                     .failedDeployment, .certificateExpiring, .certificateProblem] {
            #expect(widget.contains("case \(kind.rawValue)\n"), "widget AttentionKind lacks \(kind.rawValue)")
        }
    }

    @Test("An empty list is a real \"nothing needs attention\", saved with its date")
    func attentionEmpty() {
        let snapshot = WidgetSnapshotBuilder.attention([], now: now)
        #expect(snapshot.items.isEmpty)
        #expect(snapshot.totalCount == 0)
        #expect(snapshot.lastUpdated == now)
    }

    @Test("Snapshots saved by older builds still decode, and the SSL flag is gone")
    func legacyDecode() throws {
        let json = #"""
        {"id": "z1", "name": "example.com", "status": "active", "plan": "Unknown Plan", "requests24h": 5,
         "bytes24h": 6, "cachedRatio": 0.85, "threats24h": 0, "isProxied": true, "isSSLEnabled": true,
         "lastUpdated": 0}
        """#
        let snapshot = try JSONDecoder().decode(ZoneWidgetSnapshot.self, from: Data(json.utf8))
        #expect(snapshot.requests24h == 5)
        let encoded = try String(decoding: JSONEncoder().encode(snapshot), as: UTF8.self)
        #expect(!encoded.contains("isSSLEnabled"))
    }

    @Test("The app no longer writes made-up widget values")
    func noHardCodedValues() throws {
        for path in ["Cloudns/Core/Storage/WidgetDataStore.swift", "Cloudns/Core/Storage/WidgetSnapshotBuilder.swift"] {
            let source = try String(contentsOf: SourceTree.root.appendingPathComponent(path), encoding: .utf8)
            for banned in ["0.85", "isSSLEnabled", "Unknown Plan", "0.999", ".pages.dev", "\"main\""] {
                #expect(!source.contains(banned), "\(path) contains \(banned)")
            }
        }
    }

    // MARK: Fixtures

    private static func points(_ values: [(requests: Int, cached: Int, threats: Int)]) throws -> [AnalyticsDataPoint] {
        let items = values.map {
            #"{"dimensions": {}, "sum": {"requests": \#($0.requests), "bytes": 1, "cachedRequests": \#($0.cached), "cachedBytes": 0, "threats": \#($0.threats)}}"#
        }
        return try JSONDecoder().decode([AnalyticsDataPoint].self, from: Data("[\(items.joined(separator: ","))]".utf8))
    }

    private static func workerItems(_ json: String) throws -> [WorkerAnalyticsItem] {
        try JSONDecoder().decode([WorkerAnalyticsItem].self, from: Data(json.utf8))
    }
}
