@testable import Cloudns
import Foundation
import Testing

// MARK: - Dashboard "Needs Attention"

@Suite("Dashboard Attention Tests")
struct DashboardAttentionTests {
    private func incident(_ id: String, status: String) -> CFIncidentItem {
        CFIncidentItem(id: id, name: "Incident \(id)", status: status, impact: "minor", createdAt: nil, updatedAt: nil)
    }

    private func pack(status: String = "active", expires: String? = nil) -> CertificatePack {
        let certs = expires.map {
            [PackCertificate(id: "c1", hosts: ["example.com"], issuer: "LE", signature: "ECDSAWithSHA256", status: "active", expires_on: $0)]
        }
        return CertificatePack(id: "p1", type: "universal", hosts: ["example.com"], status: status,
                               validation_method: "txt", primary_certificate: nil, certificates: certs)
    }

    private func iso(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    @Test("No items when everything is fine")
    func emptyWhenHealthy() {
        let zones = [Zone(id: "z1", name: "example.com")]
        let resolved = incident("i1", status: "resolved")
        #expect(DashboardAttention.items(zones: zones, incidents: [resolved]).isEmpty)
    }

    @Test("Only open incidents are listed")
    func openIncidentsOnly() {
        let incidents = [
            incident("a", status: "investigating"),
            incident("b", status: "Identified"),
            incident("c", status: "monitoring"),
            incident("d", status: "resolved"),
            incident("e", status: "postmortem")
        ]
        let items = DashboardAttention.items(zones: [], incidents: incidents)
        #expect(items.map(\.targetId) == ["a", "b", "c"])
        #expect(items.allSatisfy { $0.kind == .cloudflareIncident })
    }

    @Test("Zone states map to pending, paused and development mode, ordered by urgency")
    func zoneStatesAndOrder() {
        let zones = [
            Zone(id: "dev", name: "dev.example", developmentMode: 3600),
            Zone(id: "paused", name: "paused.example", paused: true),
            Zone(id: "pending", name: "pending.example", status: "pending"),
            Zone(id: "ok", name: "ok.example", developmentMode: 0)
        ]
        let failed = PagesProject(
            id: "p", name: "landing",
            latestDeployment: PagesDeployment(id: "d", latestStage: PagesStage(name: "build", status: "failure"))
        )
        let passing = PagesProject(id: "q", name: "docs", latestDeployment: PagesDeployment(id: "e", latestStage: PagesStage(name: "deploy", status: "success")))
        let cert = DashboardAttentionItem(kind: .certificateExpiring, targetId: "z9", title: "cert.example")
        let items = DashboardAttention.items(
            zones: zones,
            incidents: [incident("i", status: "investigating")],
            pagesProjects: [failed, passing],
            certificateAlerts: [cert]
        )
        #expect(items.map(\.kind) == [
            .cloudflareIncident, .certificateExpiring, .failedDeployment, .pendingZone, .pausedZone, .developmentMode
        ])
        #expect(items.first { $0.kind == .failedDeployment }?.title == "landing")
        #expect(!items.contains { $0.targetId == "ok" })
    }

    @Test("Certificate problem states are flagged before expiry dates")
    func certificateProblemStates() {
        let zone = Zone(id: "z", name: "example.com")
        for state in ["expired", "pending_expiration", "validation_timed_out", "issuance_timed_out", "deployment_timed_out", "initializing_timed_out"] {
            let alert = DashboardAttention.certificateAlert(zone: zone, packs: [pack(status: state)])
            #expect(alert?.kind == .certificateProblem, "state \(state)")
        }
        #expect(DashboardAttention.certificateAlert(zone: zone, packs: [pack(status: "active")]) == nil)
        #expect(DashboardAttention.certificateAlert(zone: zone, packs: []) == nil)
    }

    @Test("Certificates expiring within 14 days are flagged")
    func certificateExpiryWindow() {
        let zone = Zone(id: "z", name: "example.com")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let soon = pack(expires: iso(now.addingTimeInterval(5 * 86_400)))
        let later = pack(expires: iso(now.addingTimeInterval(30 * 86_400)))
        #expect(DashboardAttention.certificateAlert(zone: zone, packs: [soon], now: now)?.kind == .certificateExpiring)
        #expect(DashboardAttention.certificateAlert(zone: zone, packs: [later], now: now) == nil)
        #expect(DashboardAttention.certificateAlert(zone: zone, packs: [later, soon], now: now)?.targetId == "z")
    }

    @Test("Item ids are unique per kind and target")
    func itemIds() {
        let a = DashboardAttentionItem(kind: .pausedZone, targetId: "z", title: "x")
        let b = DashboardAttentionItem(kind: .pendingZone, targetId: "z", title: "x")
        #expect(a.id != b.id)
    }
}

// MARK: - Pages latest deployment

@Suite("Pages Latest Deployment Tests")
struct PagesLatestDeploymentTests {
    private func decode(_ json: String) throws -> PagesProject {
        try JSONDecoder().decode(PagesProject.self, from: Data(json.utf8))
    }

    @Test("Failed latest stage is detected")
    func failedStage() throws {
        let project = try decode(#"{"id":"1","name":"landing","latest_deployment":{"id":"d1","latest_stage":{"name":"build","status":"failure"}}}"#)
        #expect(project.latestDeploymentFailed)
        #expect(project.latestDeployment?.id == "d1")
    }

    @Test("Successful, missing or malformed deployments are not failures")
    func notFailed() throws {
        #expect(try !decode(#"{"id":"1","name":"a","latest_deployment":{"id":"d","latest_stage":{"name":"deploy","status":"success"}}}"#).latestDeploymentFailed)
        #expect(try !decode(#"{"id":"1","name":"a"}"#).latestDeploymentFailed)
        let malformed = try decode(#"{"id":"1","name":"a","latest_deployment":"oops"}"#)
        #expect(malformed.latestDeployment == nil)
        #expect(!malformed.latestDeploymentFailed)
    }
}

// MARK: - Zone quick actions

@Suite("Zone Quick Actions Tests")
@MainActor
struct ZoneQuickActionsTests {
    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "cloudns.tests.\(UUID().uuidString)"))
    }

    @Test("Under Attack falls back to medium when the previous level is unknown")
    func fallbackLevel() throws {
        let model = ZoneQuickActionsViewModel(zoneId: "z1", paused: false, developmentMode: nil, defaults: try makeDefaults())
        #expect(model.restoreLevel() == ZoneQuickActionsViewModel.fallbackSecurityLevel)
        #expect(ZoneQuickActionsViewModel.fallbackSecurityLevel == "medium")
    }

    @Test("Under Attack restores the stored level, never under_attack itself")
    func storedLevel() throws {
        let defaults = try makeDefaults()
        let key = "cloudns.quickActions.previousSecurityLevel.z1"
        let model = ZoneQuickActionsViewModel(zoneId: "z1", paused: false, developmentMode: nil, defaults: defaults)
        defaults.set("high", forKey: key)
        #expect(model.restoreLevel() == "high")
        defaults.set("under_attack", forKey: key)
        #expect(model.restoreLevel() == "medium")
        defaults.set("", forKey: key)
        #expect(model.restoreLevel() == "medium")
        let other = ZoneQuickActionsViewModel(zoneId: "z2", paused: false, developmentMode: nil, defaults: defaults)
        defaults.set("essentially_off", forKey: key)
        #expect(other.restoreLevel() == "medium")
    }
}
