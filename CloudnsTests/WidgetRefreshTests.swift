//
//  WidgetRefreshTests.swift
//  CloudnsTests
//
//  Background refresh of the widget snapshots (BGAppRefreshTask + refresh on opening the app).
//

@testable import Cloudns
import Foundation
import Testing

@Suite("Widget Refresh Tests")
@MainActor
struct WidgetRefreshTests {
    @Test("Info.plist allows the refresh task and the fetch background mode")
    func testInfoPlist() throws {
        let url = SourceTree.root.appendingPathComponent("Cloudns/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        let identifiers = plist?["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
        #expect(identifiers.contains(WidgetBackgroundRefresh.taskIdentifier))
        #expect((plist?["UIBackgroundModes"] as? [String] ?? []).contains("fetch"))
    }

    @Test("The task identifier is not tied to the bundle id, which signing tools rename")
    func testIdentifierIndependentOfBundle() {
        #expect(!WidgetBackgroundRefresh.taskIdentifier.contains("com.lbyan"))
        #expect(WidgetBackgroundRefresh.earliestInterval >= 15 * 60)
    }

    @Test("Refresh only when signed in with a shared container, at most every five minutes unless forced")
    func testShouldRun() {
        let now = Date(timeIntervalSince1970: 10_000)
        let recent = now.addingTimeInterval(-60)
        let old = now.addingTimeInterval(-WidgetSnapshotRefresher.foregroundThrottle - 1)
        #expect(!WidgetSnapshotRefresher.shouldRun(force: true, isSignedIn: false, isSharingAvailable: true, lastRun: nil, now: now))
        #expect(!WidgetSnapshotRefresher.shouldRun(force: true, isSignedIn: true, isSharingAvailable: false, lastRun: nil, now: now))
        #expect(WidgetSnapshotRefresher.shouldRun(force: false, isSignedIn: true, isSharingAvailable: true, lastRun: nil, now: now))
        #expect(!WidgetSnapshotRefresher.shouldRun(force: false, isSignedIn: true, isSharingAvailable: true, lastRun: recent, now: now))
        #expect(WidgetSnapshotRefresher.shouldRun(force: false, isSignedIn: true, isSharingAvailable: true, lastRun: old, now: now))
        #expect(WidgetSnapshotRefresher.shouldRun(force: true, isSignedIn: true, isSharingAvailable: true, lastRun: recent, now: now))
    }

    @Test("Status snapshot keeps the indicator, incident count and first incident")
    func testStatusSnapshot() throws {
        let now = Date(timeIntervalSince1970: 5_000)
        let summary = CFStatusSummary(status: CFOverallStatus(indicator: "minor", description: "Minor Service Outage"),
                                      components: [], incidents: [])
        let snapshot = try #require(WidgetSnapshotBuilder.status(summary, now: now))
        #expect(snapshot.indicator == "minor")
        #expect(snapshot.description == "Minor Service Outage")
        #expect(snapshot.activeIncidentsCount == 0)
        #expect(snapshot.latestIncidentTitle == nil)
        #expect(snapshot.lastUpdated == now)
    }
}
