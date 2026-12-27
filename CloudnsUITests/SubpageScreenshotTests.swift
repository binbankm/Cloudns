import UIKit
import XCTest

/// Captures the third-level pages (detail pages, create/edit sheets, nested settings) that
/// `ScreenshotTests` does not reach, by crawling every entry row of each module in demo mode.
///
/// Demo mode answers every request locally (no network, no real key); writes only return an empty
/// success, so tapping through rows cannot change any real account.
/// Each captured page is also logged to `manifest-<tag>.txt` in `SCREENSHOT_DIR`
/// (`SCREENSHOT_TAG` from CI, so parallel group artifacts keep separate manifests) as
/// `file name <TAB> navigation path` so the review can map files back to pages.
/// Run one module group per test method so CI can split the groups across parallel jobs.
@MainActor
final class SubpageScreenshotTests: XCTestCase {
    private var theme: String { ProcessInfo.processInfo.environment["CLOUDNS_THEME"] ?? "light" }
    private var accent: String { ProcessInfo.processInfo.environment["CLOUDNS_ACCENT"] ?? "orange" }
    private var variant: String { accent == "orange" ? theme : "\(theme)-\(accent)" }
    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }

    /// Labels of the buttons that close a sheet without saving.
    private let dismissLabels = ["取消", "关闭", "完成", "Cancel", "Close", "Done"]
    /// Labels of toolbar buttons that open a create sheet.
    private let addPredicate = NSPredicate(
        format: "identifier CONTAINS[c] 'add' OR label IN %@",
        ["添加", "新建", "创建", "Add", "plus", "新增"]
    )
    private let editPredicate = NSPredicate(format: "label IN %@", ["编辑", "Edit"])

    /// Titles of pages already captured in this test, so the same page reached twice is skipped.
    private var seen = Set<String>()
    private var budget = 90

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    // MARK: - Launch and capture

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-themePreference", theme,
            "-themeColor", accent,
            "-DisableAnimations",
            "-CloudnsDemoMode"
        ]
        app.launch()
        _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
        waitForIdle(app)
        return app
    }

    /// Waits until the navigation signature is stable for two polls (the
    /// page finished pushing/loading), instead of fixed sleeps that either
    /// capture mid-transition or waste the group's time budget. Bounded:
    /// a page that never settles still gets captured after `timeout`.
    private func waitForIdle(_ app: XCUIApplication, timeout: TimeInterval = 6) {
        let deadline = Date().addingTimeInterval(timeout)
        var last = signature(app)
        var stablePolls = 0
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.3)
            let current = signature(app)
            if current == last {
                stablePolls += 1
                if stablePolls >= 2 { return }
            } else {
                stablePolls = 0
                last = current
            }
        }
    }

    private func snap(_ app: XCUIApplication, _ name: String, path: String) {
        waitForIdle(app, timeout: 4)
        let shot = app.screenshot()
        let file = "\(device)-\(variant)-\(name)"
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = file
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: folder.appendingPathComponent("\(file).png"))
        let tag = ProcessInfo.processInfo.environment["SCREENSHOT_TAG"] ?? "\(device)-\(variant)"
        let manifest = folder.appendingPathComponent("manifest-\(tag).txt")
        let line = "\(file).png\t\(path)\n"
        if let handle = try? FileHandle(forWritingTo: manifest) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: manifest)
        }
        budget -= 1
    }

    // MARK: - Navigation helpers

    /// Identifies the page on top: the titles of every navigation bar, outermost first.
    private func signature(_ app: XCUIApplication) -> String {
        app.navigationBars.allElementsBoundByIndex.map(\.identifier).joined(separator: " › ")
    }

    private func topTitle(_ app: XCUIApplication) -> String {
        app.navigationBars.allElementsBoundByIndex.last?.identifier ?? ""
    }

    private func openTab(_ app: XCUIApplication, index: Int) {
        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 4) else { return }
        for _ in 0 ..< 3 where tabBar.buttons.count < 5 {
            drag(app, from: 0.32, to: 0.78)
        }
        let button = tabBar.buttons.element(boundBy: index)
        if button.exists { button.tap() }
        waitForIdle(app)
    }

    /// One gentle drag instead of `swipeUp`: a fling keeps the main thread
    /// busy with lazy-row churn and deceleration, and the next UI query
    /// then times out ("main thread busy") losing the whole group.
    private func drag(_ app: XCUIApplication, from startY: CGFloat, to endY: CGFloat) {
        // Drag at the right edge, not the centre: a centre press lands on a
        // row/menu/toggle (Settings above all) and the app then never goes
        // idle, timing out the next UI query.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: startY))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: endY)))
        Thread.sleep(forTimeInterval: 0.4)
    }

    private func scrollDown(_ app: XCUIApplication) {
        drag(app, from: 0.72, to: 0.38)
    }

    private func scrollToTop(_ app: XCUIApplication) {
        for _ in 0 ..< 3 {
            drag(app, from: 0.32, to: 0.78)
        }
    }

    /// Closes alerts, confirmation dialogs and menus left open by a tap that did not navigate.
    private func dismissTransient(_ app: XCUIApplication) {
        if app.alerts.count > 0 {
            let alert = app.alerts.firstMatch
            let cancel = alert.buttons.matching(NSPredicate(format: "label IN %@", dismissLabels)).firstMatch
            if cancel.exists { cancel.tap() } else { alert.buttons.firstMatch.tap() }
            waitForIdle(app, timeout: 3)
        }
        let sheetCancel = app.sheets.buttons.matching(NSPredicate(format: "label IN %@", dismissLabels)).firstMatch
        if sheetCancel.exists {
            sheetCancel.tap()
            waitForIdle(app, timeout: 3)
        }
        // An open menu or popover: tap the navigation title area, which is inert.
        if app.menus.count > 0 || app.popovers.count > 0 {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09)).tap()
            waitForIdle(app, timeout: 3)
        }
    }

    /// Goes back until the top page has `target` as signature. Returns false when that fails.
    @discardableResult
    private func returnTo(_ app: XCUIApplication, _ target: String) -> Bool {
        for _ in 0 ..< 4 {
            if signature(app) == target { return true }
            dismissTransient(app)
            if signature(app) == target { return true }
            let bars = app.navigationBars.allElementsBoundByIndex
            guard let bar = bars.last else { break }
            let close = bar.buttons.matching(NSPredicate(format: "label IN %@", dismissLabels)).firstMatch
            let back = bar.buttons["BackButton"].firstMatch
            if close.exists && close.isHittable {
                close.tap()
            } else if back.exists && back.isHittable {
                back.tap()
            } else if bar.buttons.firstMatch.exists && bar.buttons.firstMatch.isHittable {
                bar.buttons.firstMatch.tap()
            } else {
                let window = app.windows.firstMatch
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
                    .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            }
            waitForIdle(app)
            // A sheet with unsaved changes may ask to discard them.
            let discard = app.buttons.matching(NSPredicate(format: "label IN %@", ["放弃更改", "放弃", "Discard Changes"])).firstMatch
            if discard.exists { discard.tap(); waitForIdle(app, timeout: 3) }
        }
        return signature(app) == target
    }

    /// The first text of every list row on the page (scrolling down a few screens), skipping rows that
    /// hold a switch, a text field or a slider so the crawl never flips a setting or types into a form.
    private func rowKeys(_ app: XCUIApplication, limit: Int) -> [String] {
        var keys: [String] = []
        // Labels of rows holding a control, collected once per page: asking
        // every cell for its switches/fields was a UI query per cell and
        // the main source of snapshot timeouts on hub pages.
        let controlLabels = Set(
            app.switches.allElementsBoundByIndex.map(\.label)
                + app.textFields.allElementsBoundByIndex.map(\.label)
                + app.sliders.allElementsBoundByIndex.map(\.label)
        )
        let windowHeight = app.windows.firstMatch.frame.height
        for pass in 0 ..< 3 {
            let before = keys.count
            // Unified card pages have no list cells: entry rows are
            // full-width buttons. One filtered snapshot per pass.
            let buttons = app.buttons.matching(
                NSPredicate(format: "label != '' AND identifier != 'BackButton'")
            ).allElementsBoundByIndex
            for button in buttons {
                guard button.exists, button.isHittable, button.frame.height >= 44,
                      button.frame.width >= 200, button.frame.minY > 110,
                      button.frame.maxY < windowHeight - 80 else { continue }
                let key = button.label.trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty || keys.contains(key) || controlLabels.contains(key) { continue }
                if dismissLabels.contains(key) { continue }
                if ["删除", "退出", "移除", "Delete", "Log Out"].contains(where: { key.contains($0) }) { continue }
                keys.append(key)
                if keys.count >= limit { return keys }
            }
            // Plain-list pages (DNS, logs): rows are cells. Only enumerate
            // them when the page actually has cells.
            if app.cells.firstMatch.exists {
                for cell in app.cells.allElementsBoundByIndex where cell.exists && cell.isHittable && cell.frame.height >= 44 {
                    let label = cell.staticTexts.firstMatch.exists ? cell.staticTexts.firstMatch.label : cell.label
                    let key = label.trimmingCharacters(in: .whitespacesAndNewlines)
                    if key.isEmpty || keys.contains(key) || controlLabels.contains(key) { continue }
                    keys.append(key)
                    if keys.count >= limit { return keys }
                }
            }
            if keys.count == before { break }
            if pass < 2 { scrollDown(app) }
        }
        return keys
    }

    private func cell(_ app: XCUIApplication, key: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label == %@", key)).firstMatch
    }

    /// Scrolls from the top until the row whose first text is `key` is on screen, then taps it.
    private func tapRow(_ app: XCUIApplication, key: String) -> Bool {
        scrollToTop(app)
        for _ in 0 ..< 5 {
            let row = cell(app, key: key)
            if row.exists && row.isHittable {
                row.tap()
                return true
            }
            let button = app.buttons.matching(NSPredicate(format: "label == %@", key)).firstMatch
            if button.exists && button.isHittable {
                button.tap()
                return true
            }
            scrollDown(app)
        }
        return false
    }

    private func safeName(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        let mapped = text.unicodeScalars.map { allowed.contains($0) && $0.isASCII ? Character($0) : "_" }
        return String(String(mapped).prefix(24))
    }

    /// A hittable button matching `predicate` in the navigation area (top 180 points), if any.
    private func topBarButton(_ app: XCUIApplication, predicate: NSPredicate) -> XCUIElement? {
        let candidates = app.buttons.matching(predicate).allElementsBoundByIndex
        return candidates.first { $0.exists && $0.isHittable && $0.frame.minY < 180 && $0.frame.height < 80 }
    }

    /// Opens the toolbar button matching `predicate` on the current page, captures the sheet it presents and closes it.
    private func captureSheet(_ app: XCUIApplication, predicate: NSPredicate, name: String, path: String) {
        let here = signature(app)
        // iOS 26 lays toolbar items out next to the bar rather than inside it, so look in the top strip of the window.
        guard let button = topBarButton(app, predicate: predicate) else { return }
        button.tap()
        waitForIdle(app)
        if signature(app) != here {
            let title = topTitle(app)
            if !seen.contains(title) {
                seen.insert(title)
                snap(app, name, path: "\(path) › \(title)")
            }
        } else if app.menus.count > 0 {
            // The add button is a menu (several things can be created): capture the menu itself.
            snap(app, name + "-menu", path: "\(path) › 菜单")
        }
        returnTo(app, here)
    }

    /// Captures the current page, its create/edit sheets, and the pages behind its rows.
    /// A page with a search field is treated as a list: only its first row is opened (the rest are the same page
    /// with other data). Any other page is a hub: up to `hubRows` rows are opened.
    private func explore(_ app: XCUIApplication, name: String, path: String, depth: Int, hubRows: Int = 12) {
        guard budget > 0 else { return }
        let here = signature(app)
        let title = topTitle(app)
        if !seen.contains(title) || depth > 0 {
            if !seen.contains(title) {
                seen.insert(title)
                snap(app, name, path: path)
            }
        }
        captureSheet(app, predicate: addPredicate, name: name + "-add", path: path)
        captureSheet(app, predicate: editPredicate, name: name + "-edit", path: path)
        guard depth > 0 else { return }

        let isList = app.searchFields.count > 0
        let keys = rowKeys(app, limit: isList ? 1 : hubRows)
        for (index, key) in keys.enumerated() {
            guard budget > 0 else { return }
            guard tapRow(app, key: key) else { continue }
            waitForIdle(app)
            if signature(app) != here {
                explore(app, name: "\(name)-\(index + 1)", path: "\(path) › \(key)", depth: depth - 1, hubRows: hubRows)
                if !returnTo(app, here) { return }
            } else {
                dismissTransient(app)
            }
        }
    }

    /// Collects the identifiers starting with `prefix` on the current page (scrolling through it).
    /// Stops as soon as `needed` ids are known: scrolling a hub whose entries are
    /// already collected only risks the idle/query timeouts seen on Settings,
    /// and one scroll with no new ids does not mean the tail is reached (lazy
    /// rows materialise late), so require three barren passes before giving up.
    private func entryIds(_ app: XCUIApplication, prefix: String, needed: Int) -> [String] {
        var ids: [String] = []
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        var barrenPasses = 0
        for _ in 0 ..< 12 {
            let before = ids.count
            for element in query.allElementsBoundByIndex where !ids.contains(element.identifier) {
                ids.append(element.identifier)
            }
            if ids.count >= needed { break }
            if ids.count == before {
                barrenPasses += 1
                if barrenPasses >= 3 { break }
            } else {
                barrenPasses = 0
            }
            scrollDown(app)
            Thread.sleep(forTimeInterval: 0.5)
        }
        scrollToTop(app)
        return ids
    }

    private func tapEntry(_ app: XCUIApplication, id: String) -> Bool {
        let element = app.buttons[id].firstMatch
        scrollToTop(app)
        for _ in 0 ..< 10 {
            if element.exists && element.isHittable {
                element.tap()
                return true
            }
            scrollDown(app)
        }
        return false
    }

    /// Opens each entry (`ids[range]`) of a hub page and explores it `depth` levels deep.
    private func crawlEntries(_ app: XCUIApplication, prefix: String, tag: String, range: Range<Int>, depth: Int = 2, reopen: () -> Bool) {
        guard reopen() else {
            snap(app, "c-\(tag)-hub-missing", path: tag)
            return
        }
        waitForIdle(app, timeout: 8)
        Thread.sleep(forTimeInterval: 1)
        let ids = entryIds(app, prefix: prefix, needed: range.upperBound)
        let hub = signature(app)
        // Pages the main screenshot pass already captured are explored but not captured again.
        seen.insert(topTitle(app))
        for index in range where index < ids.count {
            guard budget > 0 else { break }
            let id = ids[index]
            if signature(app) != hub && !returnTo(app, hub) {
                app.terminate()
                app.launch()
                _ = app.tabBars.firstMatch.waitForExistence(timeout: 10)
                waitForIdle(app)
                guard reopen() else { return }
            }
            guard tapEntry(app, id: id) else { continue }
            waitForIdle(app, timeout: 8)
            let short = safeName(String(id.dropFirst(prefix.count)))
            explore(app, name: "c-\(tag)-\(index + 1)-\(short)", path: "\(tag) › \(topTitle(app))", depth: depth)
            returnTo(app, hub)
        }
    }

    private func openDemoZone(_ app: XCUIApplication) -> Bool {
        if !topTitle(app).isEmpty, app.buttons["zone-group-dns"].exists { return true }
        openTab(app, index: 1)
        let zone = app.staticTexts["example.com"].firstMatch
        guard zone.waitForExistence(timeout: 8) else { return false }
        zone.tap()
        waitForIdle(app, timeout: 8)
        return true
    }

    // MARK: - Module groups

    // The A groups and the old combined settings/tools group hit the 32-minute crawl timeout in
    // round 3 (run 51839941807), so they are split into smaller groups; each job now crawls
    // well under the limit and a slow group no longer loses the others' screenshots.
    func testZoneSubpagesA1() {
        let app = launch()
        // The zone page lists feature groups ("zone-group-…") and single-page groups ("zone-nav-…");
        // groups add one level, so zone entries are explored three levels deep.
        crawlEntries(app, prefix: "zone-", tag: "zone", range: 0 ..< 2, depth: 3) { openDemoZone(app) }
    }

    func testZoneSubpagesA1b() {
        let app = launch()
        crawlEntries(app, prefix: "zone-", tag: "zone", range: 2 ..< 3, depth: 3) { openDemoZone(app) }
    }

    func testZoneSubpagesA2() {
        let app = launch()
        crawlEntries(app, prefix: "zone-", tag: "zone", range: 3 ..< 5, depth: 3) { openDemoZone(app) }
    }

    func testZoneSubpagesB() {
        let app = launch()
        crawlEntries(app, prefix: "zone-", tag: "zone", range: 5 ..< 40, depth: 3) { openDemoZone(app) }
    }

    func testDeveloperSubpagesA1() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 0 ..< 3) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testDeveloperSubpagesA1b() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 3 ..< 5) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testDeveloperSubpagesA2() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 5 ..< 9) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testDeveloperSubpagesB1() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 9 ..< 15) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testDeveloperSubpagesB1b() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 15 ..< 20) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testDeveloperSubpagesB2() {
        let app = launch()
        crawlEntries(app, prefix: "hub-", tag: "dev", range: 20 ..< 40) {
            openTab(app, index: 2)
            return app.buttons["hub-bolt.fill"].waitForExistence(timeout: 6)
        }
    }

    func testSettingsSubpages1() {
        let app = launch()
        crawlEntries(app, prefix: "settings-", tag: "set", range: 0 ..< 4, depth: 0) {
            openTab(app, index: 4)
            return app.navigationBars.count > 0
        }
    }

    func testSettingsSubpages1b() {
        let app = launch()
        crawlEntries(app, prefix: "settings-", tag: "set", range: 4 ..< 8, depth: 0) {
            openTab(app, index: 4)
            return app.navigationBars.count > 0
        }
    }

    func testSettingsSubpages2() {
        let app = launch()
        crawlEntries(app, prefix: "settings-", tag: "set", range: 8 ..< 40, depth: 0) {
            openTab(app, index: 4)
            return app.navigationBars.count > 0
        }
    }

    func testToolsAndZonesSubpages() {
        let app = launch()
        // Tools are grid cards, not list rows: crawl them by their "tool-" accessibility ids.
        crawlEntries(app, prefix: "tool-", tag: "tool", range: 0 ..< 40, depth: 0) {
            openTab(app, index: 3)
            return app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH %@", "tool-")
            ).firstMatch.waitForExistence(timeout: 6)
        }
        // Domains list: the add-zone sheet.
        openTab(app, index: 1)
        captureSheet(app, predicate: addPredicate, name: "c-zones-add", path: "域名")
    }
}
