//
//  WidgetSharingFixTests.swift
//  CloudnsTests
//
//  Device report 2026-12-25 19:35: signed in, yet the widget's domain picker only offered
//  "Open Cloudns and sign in first"; tapping the widget opened "preview-zone" and showed
//  Cloudflare's raw English error (Code 7003).
//

@testable import Cloudns
import Foundation
import SwiftUI
import Testing

// MARK: - Which container each half opens

@Suite("Widget Group Resolution Tests")
struct WidgetGroupResolutionTests {
    @Test("A group both profiles grant beats one only this half has")
    func testSharedGroupFirst() {
        let own = ["group.com.lbyan.Cloudns.MINE", "group.com.lbyan.Cloudns.BOTH"]
        // The project's own id is still tried first.
        let found = SharedAppGroup.resolve(profileGroups: own, peerGroups: ["group.com.lbyan.Cloudns.BOTH"]) { _ in true }
        #expect(found == SharedAppGroup.defaultIdentifier)
        // When it doesn't open, the group in both profiles wins over the one only this half has.
        let withoutDefault = SharedAppGroup.resolve(profileGroups: own, peerGroups: ["group.com.lbyan.Cloudns.BOTH"]) {
            $0 != SharedAppGroup.defaultIdentifier
        }
        #expect(withoutDefault == "group.com.lbyan.Cloudns.BOTH")
    }

    @Test("Without the other profile the old order is kept")
    func testNoPeerKeepsOrder() {
        let found = SharedAppGroup.resolve(profileGroups: ["group.other", "group.com.lbyan.Cloudns.X"], peerGroups: []) {
            $0 != SharedAppGroup.defaultIdentifier
        }
        #expect(found == "group.com.lbyan.Cloudns.X")
    }

    @Test("Each half finds the other's embedded profile")
    func testPeerProfileURL() {
        let app = URL(fileURLWithPath: "/var/containers/Bundle/Application/X/Cloudns.app")
        let appex = app.appendingPathComponent("PlugIns/CloudnsWidgets.appex")
        #expect(SharedAppGroup.peerProfileURL(from: app)?.path == appex.appendingPathComponent("embedded.mobileprovision").path)
        #expect(SharedAppGroup.peerProfileURL(from: appex)?.path == app.appendingPathComponent("embedded.mobileprovision").path)
    }

    @Test("Profile comparison for the Settings row")
    func testProfileMatch() {
        #expect(SharedAppGroup.profileMatch(own: [], peer: [], group: nil) == .noProfiles)
        #expect(SharedAppGroup.profileMatch(own: ["g.a"], peer: [], group: "g.a") == .peerMissing)
        #expect(SharedAppGroup.profileMatch(own: ["g.a"], peer: ["g.b"], group: "g.a") == .mismatch)
        #expect(SharedAppGroup.profileMatch(own: ["g.a"], peer: ["g.a", "g.b"], group: "g.a") == .shared(group: "g.a"))
    }
}

// MARK: - Signing methods

/// Cloudns has to work however it is signed. The group lists below follow what each kind of signer
/// puts in the embedded profile; the default group never opens in a re-signed build.
@Suite("Signing Method Group Tests")
struct SigningMethodGroupTests {
    private func resolve(app: [String], widget: [String], opens: Set<String>) -> (app: String?, widget: String?) {
        (SharedAppGroup.resolve(profileGroups: app, peerGroups: widget) { opens.contains($0) },
         SharedAppGroup.resolve(profileGroups: widget, peerGroups: app) { opens.contains($0) })
    }

    @Test("Personal certificate + profile (LcSign): five generic groups, both halves agree")
    func testPersonalCertificate() {
        let groups = (1 ... 5).map { "group.5b0d9144a492be9f.\($0)" }
        let found = resolve(app: groups.shuffled(), widget: groups.shuffled(), opens: Set(groups))
        #expect(found.app == "group.5b0d9144a492be9f.1")
        #expect(found.app == found.widget)
    }

    @Test("Free Apple ID (SideStore/AltStore style): the renamed group with the signer's team id")
    func testFreeAppleID() {
        let group = "group.com.lbyan.Cloudns.ABCDE12345"
        let found = resolve(app: [group], widget: [group], opens: [group])
        #expect(found.app == group)
        #expect(found.widget == group)
    }

    @Test("Enterprise certificate: an unrelated company group is still used")
    func testEnterprise() {
        let found = resolve(app: ["group.com.example.shared", "group.*"], widget: ["group.com.example.shared"],
                            opens: ["group.com.example.shared"])
        #expect(found.app == "group.com.example.shared")
        #expect(found.widget == "group.com.example.shared")
    }

    @Test("Xcode or unsigned build: the project's own group")
    func testOwnGroup() {
        let found = resolve(app: [], widget: [], opens: [SharedAppGroup.defaultIdentifier])
        #expect(found.app == SharedAppGroup.defaultIdentifier)
    }

    @Test("No usable group: nil, which the widget turns into a notice instead of a placeholder")
    func testNoGroup() {
        let found = resolve(app: ["group.*"], widget: [], opens: [])
        #expect(found.app == nil)
        #expect(WidgetNotice.forWidget(isPreview: false, isSharingAvailable: found.app != nil, hasData: true) == .sharingUnavailable)
    }
}

// MARK: - Placeholder ids never become links or requests

@Suite("Widget Identifier Tests")
struct WidgetIdentifierTests {
    @Test("Sample, notice and malformed ids are not usable")
    func testPlaceholders() {
        for id in ["preview-zone", "Preview-Zone", "placeholder-zone-id", "placeholder", "placeholder-worker",
                   "cloudns.notice.open-app", "demo-mode-placeholder", "", "  ", "a/b", "zone?x=1", "域名"] {
            #expect(!WidgetIdentifier.isUsable(id), "\(id)")
        }
    }

    @Test("Real Cloudflare ids and names are usable")
    func testRealIds() {
        for id in ["023e105f4ecef8ad9ca31a8372d0c353", "zone12345", "my-cool-worker", "my_worker.v2", "d0000000000000000000000000000001"] {
            #expect(WidgetIdentifier.isUsable(id), "\(id)")
        }
    }

    @Test("Widget links fall back to the app's home for placeholder ids")
    func testLinks() {
        #expect(WidgetLink.zone("preview-zone") == WidgetLink.home)
        #expect(WidgetLink.worker("placeholder-worker") == WidgetLink.home)
        #expect(WidgetLink.pages("placeholder-pages") == WidgetLink.home)
        #expect(WidgetLink.zone("abc123")?.absoluteString == "cloudns://zone/abc123")
        #expect(WidgetLink.worker("api")?.absoluteString == "cloudns://developer/workers/api")
        #expect(WidgetLink.pages("site")?.absoluteString == "cloudns://developer/pages/site")
    }

    @Test("No widget view builds a resource link by hand")
    func testWidgetSourcesUseWidgetLink() throws {
        let folder = SourceTree.root.appendingPathComponent("CloudnsWidgets")
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("URL(string: \"cloudns://zone/"), "\(file.lastPathComponent)")
            #expect(!text.contains("URL(string: \"cloudns://developer/"), "\(file.lastPathComponent)")
        }
    }

    @Test("A placeholder zone link opens the domain list and sends nothing")
    @MainActor
    func testRouterRejectsPlaceholder() {
        let router = DeepLinkRouter.shared
        router.activeDestination = nil
        var tab: AppTab = .dashboard
        let binding = Binding(get: { tab }, set: { tab = $0 })
        if let url = URL(string: "cloudns://zone/preview-zone") {
            router.handle(url: url, currentTab: binding)
        }
        #expect(router.activeDestination == nil)
        #expect(tab == .domains)
        #expect(router.lastUnusableLinkId == "preview-zone")

        if let url = URL(string: "cloudns://developer/workers/placeholder-worker") {
            router.handle(url: url, currentTab: binding)
        }
        #expect(router.activeDestination == nil)
        #expect(tab == .developer)
    }
}

// MARK: - Account scope and diagnostics

@Suite("Widget Scope And Diagnostics Tests")
struct WidgetScopeAndDiagnosticsTests {
    @Test("The shared scope falls back to the signed-in email, never to default while signed in")
    func testScope() {
        #expect(WidgetDataStore.scope(stored: nil, signedIn: "me@example.com") == "me@example.com")
        #expect(WidgetDataStore.scope(stored: "", signedIn: "me@example.com") == "me@example.com")
        #expect(WidgetDataStore.scope(stored: "b@example.com", signedIn: "me@example.com") == "b@example.com")
        #expect(WidgetDataStore.scope(stored: nil, signedIn: nil) == "default")
    }

    @Test("Diagnostics keep each event's time and the last outcome, and survive a round trip")
    func testDiagnostics() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        let later = start.addingTimeInterval(60)
        let saved = start.addingTimeInterval(-300)
        let diag = WidgetDiagnostics()
            .recording(.snapshot, group: "g.a", zoneCount: 0, outcome: .init(notice: .openAppFirst), at: start)
            .recording(.timeline, group: "g.a", zoneCount: 27, outcome: .init(dataUpdated: saved), at: later)
            .recording(.timeline, group: "g.a", zoneCount: 27, at: later)
        #expect(diag.events[.snapshot] == start)
        #expect(diag.lastActivity == later)
        #expect(diag.zoneCount == 27)
        // A run without an outcome (worker or pages widget) keeps the zone widget's last one.
        #expect(diag.lastOutcome == .init(notice: nil, dataUpdated: saved))
        let decoded = try JSONDecoder().decode(WidgetDiagnostics.self, from: JSONEncoder().encode(diag))
        #expect(decoded == diag)
    }

    @Test("Records written by older builds decode, or reset instead of failing")
    func testOlderRecords() {
        let withoutOutcome = Data(#"{"group":"g.a","events":[],"zoneCount":3}"#.utf8)
        let decoded = try? JSONDecoder().decode(WidgetDiagnostics.self, from: withoutOutcome)
        #expect(decoded?.zoneCount == 3)
        #expect(decoded?.lastOutcome == nil)
        let withPicker = Data(#"{"events":["picker",0],"zoneCount":1}"#.utf8)
        #expect((try? JSONDecoder().decode(WidgetDiagnostics.self, from: withPicker)) == nil)
    }

    @Test("Settings hint: app side, profiles, widget record, domains")
    func testReportHint() {
        func report(app: Bool = true, own: [String] = ["g.a"], widget: [String] = ["g.a"],
                    diag: WidgetDiagnostics? = WidgetDiagnostics().recording(.timeline, group: "g.a", zoneCount: 3, at: Date()),
                    zones: Int = 3) -> WidgetSharingReport {
            WidgetSharingReport.make(isAppSideAvailable: app, appGroup: app ? "g.a" : nil, ownProfileGroups: own,
                                     widgetProfileGroups: widget, diagnostics: diag, sharedZoneCount: zones)
        }
        #expect(report(app: false).hint == .appSideUnavailable)
        #expect(report(widget: ["g.b"]).hint == .profilesDiffer)
        #expect(report(diag: nil).hint == .widgetNeverWroteHere)
        #expect(report(zones: 0).hint == .noDomainsShared)
        #expect(report().hint == .allGood)
        #expect(report(own: [], widget: []).profileMatch == .noProfiles)
        let noticed = WidgetDiagnostics().recording(.timeline, group: "g.a", zoneCount: 3, outcome: .init(notice: .openAppFirst), at: Date())
        #expect(report(diag: noticed).hint == .widgetShowsNotice)
    }

    @Test("Settings only shows its entry when a widget really has a problem")
    func testNeedsAttention() {
        func report(app: Bool = true, widget: [String] = ["g.a"], diag: WidgetDiagnostics?, zones: Int = 3) -> WidgetSharingReport {
            WidgetSharingReport.make(isAppSideAvailable: app, appGroup: app ? "g.a" : nil, ownProfileGroups: ["g.a"],
                                     widgetProfileGroups: widget, diagnostics: diag, sharedZoneCount: zones)
        }
        let ran = WidgetDiagnostics().recording(.timeline, group: "g.a", zoneCount: 3, outcome: .init(dataUpdated: Date()), at: Date())
        #expect(!report(diag: ran).needsAttention)
        // No widget placed: nothing to flag.
        #expect(!report(diag: nil).needsAttention)
        #expect(report(app: false, diag: nil).needsAttention)
        #expect(report(widget: ["g.b"], diag: ran).needsAttention)
        #expect(report(diag: ran, zones: 0).needsAttention)
    }
}

// MARK: - Cloudflare errors shown to the user

@Suite("Cloudflare Error Presenter Tests")
struct CloudflareErrorPresenterTests {
    private let routeError = "Could not route to /client/v4/zones/preview-zone, perhaps your object identifier is invalid? (Code 7003)"

    @Test("Code 7003 becomes 'not found', with the original kept as detail")
    func testNotFound() {
        let shown = CloudflareErrorPresenter.present(routeError, language: "zh-Hans")
        #expect(shown.summary == CloudflareErrorPresenter.summary(for: .notFound))
        #expect(shown.detail == routeError)
        // Known codes are summarized in every language, English included.
        #expect(CloudflareErrorPresenter.present(routeError, language: "en").summary == CloudflareErrorPresenter.summary(for: .notFound))
    }

    @Test("Authentication and rate-limit codes")
    func testKnownKinds() {
        #expect(CloudflareErrorPresenter.kind(forCode: 10000) == .authentication)
        #expect(CloudflareErrorPresenter.kind(forCode: 9103) == .authentication)
        #expect(CloudflareErrorPresenter.kind(forCode: 971) == .rateLimited)
        #expect(CloudflareErrorPresenter.kind(forCode: 81044) == .notFound)
        #expect(CloudflareErrorPresenter.kind(forCode: 1004) == nil)
    }

    @Test("Unknown codes: generic summary outside English, raw text in English")
    func testUnknownCode() {
        let raw = "DNS Validation Error (Code 1004)"
        let zh = CloudflareErrorPresenter.present(raw, language: "zh-Hans")
        #expect(zh.summary != raw)
        #expect(zh.summary.contains("1004"))
        #expect(zh.detail == raw)
        #expect(CloudflareErrorPresenter.present(raw, language: "en") == PresentedError(summary: raw, detail: nil))
    }

    @Test("Translated text passes through; untranslated English is folded away")
    func testPassThrough() {
        #expect(CloudflareErrorPresenter.present("网络连接已断开", language: "zh-Hans") == PresentedError(summary: "网络连接已断开", detail: nil))
        let english = CloudflareErrorPresenter.present("GraphQL Query Failed", language: "zh-Hans")
        #expect(english.summary != "GraphQL Query Failed")
        #expect(english.detail == "GraphQL Query Failed")
    }

    @Test("SaaS not-enabled codes get their own summary, original folded")
    func testNotEnabled() {
        let raw = "No quota has been allocated for this zone or for this account. (Code 1404)"
        let shown = CloudflareErrorPresenter.present(raw, language: "zh-Hans")
        #expect(shown.summary == CloudflareErrorPresenter.summary(for: .notEnabled))
        #expect(shown.detail == raw)
        #expect(CloudflareErrorPresenter.kind(forCode: 1456) == .notEnabled)
    }

    @Test("A 401 with a product error code is not an authentication failure")
    func test401ProductCode() {
        let body = Data(#"{"success":false,"errors":[{"code":1456,"message":"Fallback origin is not available"}]}"#.utf8)
        let error = APIError.httpError(data: body, statusCode: 401)
        #expect(error.errorDescription?.contains("1456") == true)
        let authBody = Data(#"{"success":false,"errors":[{"code":9103,"message":"Unknown X-Auth-Key"}]}"#.utf8)
        #expect(APIError.httpError(data: authBody, statusCode: 401).errorDescription == APIError.unauthorized.errorDescription)
        #expect(APIError.httpError(data: Data(), statusCode: 401).errorDescription == APIError.unauthorized.errorDescription)
    }

    @Test("Codes are read from every '(Code N)'")
    func testCodes() {
        #expect(CloudflareErrorPresenter.codes(in: "a (Code 1) b (Code 22)") == [1, 22])
        #expect(CloudflareErrorPresenter.codes(in: "no code").isEmpty)
    }
}
