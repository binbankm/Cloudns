import UIKit
import XCTest

/// Captures review screenshots in simplified Chinese.
///
/// Runs the Debug build with `-CloudnsDemoMode` (local sample data, no network, no real key) or
/// `-CloudnsUITestScreen` for the signed-out screens. Screens are written as PNG files to
/// `SCREENSHOT_DIR` (pass `TEST_RUNNER_SCREENSHOT_DIR` to xcodebuild) and attached to the result bundle.
/// `CLOUDNS_THEME` (`light` / `dark`) picks the appearance through the app's own theme setting.
/// `CLOUDNS_ACCENT` (an `AppThemeColor` raw value, default `orange`) picks the theme color; files for a
/// non-default accent get the accent in their name (`iphone-light-mint-03-dns.png`).
@MainActor
final class ScreenshotTests: XCTestCase {
    private var theme: String { ProcessInfo.processInfo.environment["CLOUDNS_THEME"] ?? "light" }
    private var accent: String { ProcessInfo.processInfo.environment["CLOUDNS_ACCENT"] ?? "orange" }
    private var variant: String { accent == "orange" ? theme : "\(theme)-\(accent)" }
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-themePreference", theme,
            "-themeColor", accent,
            "-DisableAnimations"
        ] + extra
        app.launch()
        return app
    }

    private func snap(_ app: XCUIApplication, _ name: String, wait: UInt32 = 2) {
        sleep(wait)
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "\(device)-\(variant)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir)
        let url = folder.appendingPathComponent("\(device)-\(variant)-\(name).png")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: url)
        // Manifest line per capture, so the CI verify job can reconcile the
        // main-page screenshots against the files that actually arrived.
        // `SCREENSHOT_TAG` keeps parallel jobs' manifests apart.
        let tag = ProcessInfo.processInfo.environment["SCREENSHOT_TAG"] ?? "\(device)-\(variant)"
        let manifest = folder.appendingPathComponent("manifest-main-\(tag).txt")
        let line = "\(device)-\(variant)-\(name).png\t\(name)\n"
        if let handle = try? FileHandle(forWritingTo: manifest) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: manifest)
        }
    }

    private func openTab(_ app: XCUIApplication, index: Int, id: String) {
        let sidebar = app.descendants(matching: .any)["sidebar.\(id)"].firstMatch
        if sidebar.waitForExistence(timeout: 2) {
            sidebar.tap()
            return
        }
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 3) else { return }
        // On iOS 26 the tab bar minimizes after scrolling down; scroll back up to bring every tab back.
        if tabBar.buttons.count < 5 {
            for _ in 0 ..< 3 where tabBar.buttons.count < 5 {
                scrollUp(app)
                sleep(1)
            }
        }
        let button = tabBar.buttons.element(boundBy: index)
        if button.exists { button.tap() }
    }

    // Gentle drags, not swipes: a fling keeps the main thread busy with
    // lazy-row churn and the next UI query times out.
    private func scrollUp(_ app: XCUIApplication) {
        dragDetail(app, from: 0.32, to: 0.78)
        Thread.sleep(forTimeInterval: 0.4)
    }

    private func scrollDown(_ app: XCUIApplication) {
        dragDetail(app, from: 0.72, to: 0.38)
        Thread.sleep(forTimeInterval: 0.4)
    }

    /// On iPad the first collection view is the sidebar, so swiping it never moves the page.
    /// Drag inside the detail column (right part of the window) instead.
    private func dragDetail(_ app: XCUIApplication, from startY: CGFloat, to endY: CGFloat) {
        let window = app.windows.firstMatch
        let x: CGFloat = device == "ipad" ? 0.68 : 0.5
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: startY))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @MainActor
    func test01Onboarding() {
        let app = launch(["-CloudnsUITestScreen", "onboarding"])
        snap(app, "01-onboarding")
    }

    @MainActor
    func test02Login() {
        let app = launch(["-CloudnsUITestScreen", "login"])
        snap(app, "02-login")
    }

    @MainActor
    func test03MainScreens() {
        let app = launch(["-CloudnsDemoMode"])
        snap(app, "03-dashboard", wait: 4)
        scrollDown(app)
        snap(app, "04-dashboard-scrolled")

        openTab(app, index: 1, id: "domains")
        snap(app, "05-domains", wait: 3)

        openTab(app, index: 2, id: "developer")
        snap(app, "08-developer", wait: 3)
        scrollDown(app)
        snap(app, "09-developer-scrolled")

        openTab(app, index: 3, id: "tools")
        snap(app, "10-tools")

        openTab(app, index: 4, id: "settings")
        // Top of Settings before any scrolling: the navigation bar must be transparent with no hairline.
        snap(app, "11-settings")
        scrollDown(app)
        snap(app, "11b-settings-scrolled")
    }

    @MainActor
    func test04ZoneDetail() {
        let app = launch(["-CloudnsDemoMode"])
        openTab(app, index: 1, id: "domains")
        let zone = app.staticTexts["example.com"].firstMatch
        guard zone.waitForExistence(timeout: 8) else {
            snap(app, "06-zone-missing")
            return
        }
        zone.tap()
        snap(app, "06-zone-detail", wait: 4)
        scrollDown(app)
        snap(app, "07-zone-detail-scrolled")
        scrollDown(app)
        snap(app, "07b-zone-detail-bottom")
    }

    /// Swipe a DNS record, ask to delete it, cancel: the row must still be listed.
    @MainActor
    func test06DNSDeleteCancelKeepsRow() throws {
        let app = launch(["-CloudnsDemoMode"])
        openTab(app, index: 1, id: "domains")
        let zone = app.staticTexts["example.com"].firstMatch
        guard zone.waitForExistence(timeout: 8) else {
            snap(app, "12-dns-zone-missing")
            XCTFail("Demo zone example.com not found")
            return
        }
        zone.tap()
        sleep(3)
        // DNS pages sit in the "DNS" group of the zone page.
        guard tapElement(app, id: "zone-group-dns") else {
            snap(app, "12-dns-group-missing")
            XCTFail("DNS group entry not found")
            return
        }
        sleep(1)
        let recordsRow = app.staticTexts["解析记录"].firstMatch
        for _ in 0 ..< 4 where !(recordsRow.exists && recordsRow.isHittable) {
            scrollDown(app)
            sleep(1)
        }
        guard recordsRow.waitForExistence(timeout: 3) else {
            snap(app, "12-dns-records-missing")
            XCTFail("DNS records entry not found")
            return
        }
        recordsRow.tap()

        let rowQuery = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dns-record-'"))
        let firstRow = rowQuery.firstMatch
        guard firstRow.waitForExistence(timeout: 8) else {
            snap(app, "12-dns-records-empty")
            XCTFail("No DNS record rows")
            return
        }
        sleep(1)
        snap(app, "12-dns-records", wait: 1)
        let rowId = firstRow.identifier
        let countBefore = rowQuery.count

        firstRow.swipeLeft()
        var deleteAction = app.buttons["swipe-delete"].firstMatch
        if !deleteAction.waitForExistence(timeout: 2) {
            deleteAction = app.buttons["删除"].firstMatch
        }
        guard deleteAction.waitForExistence(timeout: 2) else {
            snap(app, "13-dns-swipe-missing")
            XCTFail("Swipe delete action not shown")
            return
        }
        snap(app, "13-dns-swipe-actions", wait: 1)
        deleteAction.tap()
        snap(app, "14-dns-delete-confirm", wait: 1)

        let cancel = app.buttons["取消"].firstMatch
        if cancel.waitForExistence(timeout: 2) && cancel.isHittable {
            cancel.tap()
        } else {
            // iPad shows the dialog as a popover: tapping outside dismisses it (same as Cancel).
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        }
        sleep(2)
        snap(app, "15-dns-after-cancel", wait: 1)

        XCTAssertTrue(app.buttons[rowId].exists, "Cancelled deletion removed the row from the list")
        XCTAssertEqual(rowQuery.count, countBefore, "Row count changed after cancelling the deletion")
    }

    @MainActor
    func test05ZoneSearch() {
        let app = launch(["-CloudnsDemoMode"])
        openTab(app, index: 1, id: "domains")
        let zone = app.staticTexts["example.com"].firstMatch
        guard zone.waitForExistence(timeout: 8) else { return }
        zone.tap()
        sleep(3)
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 2) {
            // The drawer search field appears after pulling the list down a little.
            let list = app.collectionViews.firstMatch
            if list.exists { list.swipeDown() }
        }
        guard field.waitForExistence(timeout: 3) else {
            snap(app, "06c-zone-search-missing")
            return
        }
        field.tap()
        field.typeText("cache")
        snap(app, "06c-zone-search")
    }

    // MARK: - Module pages (one screenshot per main sub-page)

    /// Opens the demo zone example.com (Pro plan). Returns false when the zone list did not load.
    private func openDemoZone(_ app: XCUIApplication) -> Bool {
        openTab(app, index: 1, id: "domains")
        let zone = app.staticTexts["example.com"].firstMatch
        guard zone.waitForExistence(timeout: 8) else { return false }
        zone.tap()
        sleep(3)
        return true
    }

    /// Scrolls until the element with `id` is on screen, then taps it.
    private func tapElement(_ app: XCUIApplication, id: String) -> Bool {
        let element = app.descendants(matching: .any)[id].firstMatch
        if element.exists && element.isHittable {
            element.tap()
            return true
        }
        for _ in 0 ..< 6 {
            scrollDown(app)
            if element.exists && element.isHittable {
                element.tap()
                return true
            }
        }
        for _ in 0 ..< 10 {
            scrollUp(app)
            if element.exists && element.isHittable {
                element.tap()
                return true
            }
        }
        return false
    }

    private func goBack(_ app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        if back.exists && back.isHittable {
            back.tap()
        } else {
            let bars = app.navigationBars.allElementsBoundByIndex
            // The detail column's bar is the last one on iPad; its first button is Back.
            if let bar = bars.last, bar.buttons.firstMatch.exists {
                bar.buttons.firstMatch.tap()
            }
        }
        sleep(1)
    }

    /// Opens each row (by its language-independent identifier), takes a screenshot, and goes back.
    private func visit(_ app: XCUIApplication, _ pages: [(id: String, name: String)]) {
        for page in pages {
            guard tapElement(app, id: page.id) else {
                snap(app, "\(page.name)-missing", wait: 0)
                continue
            }
            snap(app, page.name, wait: 3)
            goBack(app)
        }
    }

    @MainActor
    func test07ZoneModulePages() {
        let app = launch(["-CloudnsDemoMode"])
        guard openDemoZone(app) else {
            snap(app, "20-zone-missing")
            return
        }
        // Single-page groups open their page straight from the zone page.
        visit(app, [("zone-nav-chart.xyaxis.line", "20-zone-traffic")])
        visitGroup(app, "zone-group-dns", "20b-zone-group-dns", [
            ("zone-nav-checkmark.shield.fill", "21-dnssec"),
            ("zone-nav-gearshape.fill", "22-dns-settings")
        ])
        visitGroup(app, "zone-group-security", "22b-zone-group-security", [
            ("zone-nav-exclamationmark.shield.fill", "23-security-events"),
            ("zone-nav-xmark.shield", "24-waf-custom-rules"),
            ("zone-nav-shield", "25-managed-rules"),
            ("zone-nav-hand.raised.fill", "26-rate-limiting"),
            ("zone-nav-checklist", "27-ip-access-rules"),
            ("zone-nav-slider.horizontal.3", "28-security-settings"),
            ("zone-nav-doc.text.magnifyingglass", "29-client-side-security"),
            ("zone-nav-heart.text.square.fill", "30-health-checks")
        ])
        visitGroup(app, "zone-group-ssl", "30b-zone-group-ssl", [
            ("zone-nav-lock.fill", "31-ssl-overview"),
            ("zone-nav-checkmark.seal.fill", "32-edge-certificates")
        ])
        visitGroup(app, "zone-group-performance", "32b-zone-group-performance", [
            ("zone-nav-hare.fill", "33-speed"),
            ("zone-nav-tray.full.fill", "34-caching"),
            ("zone-nav-list.bullet.rectangle", "35-rules-hub")
        ])
        visitGroup(app, "zone-group-network", "35b-zone-group-network", [
            ("zone-nav-network", "36-network"),
            ("zone-nav-arrow.triangle.branch", "37-load-balancing")
        ])
        visit(app, [
            ("zone-nav-envelope.fill", "38-email-routing"),
            ("zone-nav-eye.slash.fill", "39-scrape-shield"),
            ("zone-nav-wrench.and.screwdriver.fill", "40-advanced")
        ])
    }

    /// Opens a feature group on the zone page, snaps it, visits its pages and returns to the zone page.
    private func visitGroup(_ app: XCUIApplication, _ groupId: String, _ name: String, _ pages: [(id: String, name: String)]) {
        guard tapElement(app, id: groupId) else {
            snap(app, "\(name)-missing", wait: 0)
            return
        }
        snap(app, name, wait: 2)
        visit(app, pages)
        goBack(app)
    }

    @MainActor
    func test08DeveloperModulePages() {
        let app = launch(["-CloudnsDemoMode"])
        openTab(app, index: 2, id: "developer")
        sleep(3)
        visit(app, [
            ("hub-bolt.fill", "41-workers"),
            ("hub-macwindow", "42-pages"),
            ("hub-tray.2.fill", "43-queues"),
            ("hub-cube.fill", "44-durable-objects"),
            ("hub-archivebox.fill", "45-r2"),
            ("hub-cylinder.split.1x2.fill", "46-kv-d1"),
            ("hub-bolt.horizontal.fill", "47-hyperdrive"),
            ("hub-sparkles", "48-workers-ai"),
            ("hub-brain.head.profile", "49-ai-gateway"),
            ("hub-arrow.left.arrow.right", "50-tunnels"),
            ("hub-person.badge.key.fill", "51-access-apps"),
            ("hub-shield.lefthalf.filled", "52-gateway-rules"),
            ("hub-person.badge.shield.checkmark.fill", "53-turnstile"),
            ("hub-list.bullet.indent", "54-bulk-redirects"),
            ("hub-bell.badge.fill", "55-notifications"),
            ("hub-building.columns.fill", "56-registrar"),
            ("hub-person.2.fill", "57-members"),
            ("hub-list.bullet.clipboard.fill", "58-audit-logs")
        ])
    }

    @MainActor
    func test09SettingsAndForms() {
        let app = launch(["-CloudnsDemoMode"])
        openTab(app, index: 4, id: "settings")
        sleep(2)
        visit(app, [
            ("settings-paintpalette.fill", "59-theme-color"),
            ("settings-app.dashed", "60-app-icon")
        ])

        guard openDemoZone(app) else { return }
        guard tapElement(app, id: "zone-group-dns"), tapElement(app, id: "zone-nav-server.rack") else {
            snap(app, "61-dns-records-missing")
            return
        }
        sleep(2)
        let add = app.buttons["dns-add"].firstMatch
        if add.waitForExistence(timeout: 5) {
            add.tap()
            snap(app, "61-dns-add-form", wait: 2)
            let cancel = app.buttons["取消"].firstMatch
            if cancel.exists { cancel.tap() } else { app.swipeDown() }
            sleep(1)
        }
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dns-record-'")).firstMatch
        if row.waitForExistence(timeout: 5) {
            row.tap()
            snap(app, "62-dns-edit-form", wait: 2)
        }
    }
}
