import Foundation
import Testing

/// Regression guards for the push/pop overlap bug: a transparent navigation
/// bar and safe-area-only state backgrounds let the previous page show
/// through during transitions, overlapping titles and the loading spinner.
struct TransitionStabilityTests {
    private func source(_ relativePath: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    @Test func navigationBarMatchesGroupedListInEveryState() throws {
        // The pale default-material band under the large title + search field
        // ended in a seam over the grouped list; animating the bar height
        // swept that seam across the content. The bar must be opaque, the
        // same colour as the list, divider-free, and identical at the scroll
        // edge and once scrolled so crossing the edge cannot jump either.
        let app = try source("Cloudns/App/CloudnsApp.swift")
        #expect(!app.contains("configureWithTransparentBackground"))
        #expect(app.contains("navBarAppearance.configureWithOpaqueBackground()"))
        #expect(app.contains("navBarAppearance.backgroundColor = DesignTokens.Colors.pageUIColor"))
        #expect(app.contains("navBarAppearance.shadowColor = .clear"))
        for slot in ["standardAppearance", "compactAppearance", "scrollEdgeAppearance", "compactScrollEdgeAppearance"] {
            #expect(app.contains("UINavigationBar.appearance().\(slot) = navBarAppearance"), "\(slot) must use the shared appearance")
        }
    }

    @Test func searchIsButtonExpandedAndOnlyOnLongLists() throws {
        // Search is not core anywhere: no resident drawer changing the bar
        // height mid-transition. Long lists get a toolbar button that
        // expands a field; the twelve short fixed lists have no search.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let views = root.appendingPathComponent("Cloudns/Views")
        let files = FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        var drawerUsers: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains(".searchable(") || text.contains("navigationBarDrawer") {
                drawerUsers.append(file.lastPathComponent)
            }
        }
        #expect(drawerUsers.isEmpty, "resident search drawers: \(drawerUsers)")

        let shortLists = [
            "Cloudns/Views/Tools/NetworkToolsView.swift",
            "Cloudns/Views/Developer/DeveloperHub/DeveloperHubView.swift",
            "Cloudns/Views/Settings/AccountMembersView.swift",
            "Cloudns/Views/Developer/ZeroTrust/TurnstileWidgetsView.swift",
            "Cloudns/Views/Developer/ZeroTrust/TunnelsListView.swift",
            "Cloudns/Views/Developer/ZeroTrust/BulkRedirectListsView.swift",
            "Cloudns/Views/Developer/Compute/AIGatewayView.swift",
            "Cloudns/Views/Developer/Compute/DurableObjectsView.swift",
            "Cloudns/Views/Developer/Compute/QueuesView.swift",
            "Cloudns/Views/SSL/EdgeCertificatesView.swift",
            "Cloudns/Views/Developer/Storage/KVBrowserView.swift",
            "Cloudns/Views/Developer/Storage/R2BucketsView.swift"
        ]
        for path in shortLists {
            let text = try source(path)
            #expect(!text.contains("expandableSearch"), "\(path) is a short list and must not carry search")
        }
        for path in [
            "Cloudns/Views/Zones/ZonesListView.swift",
            "Cloudns/Views/DNS/DNSRecordsView.swift",
            "Cloudns/Views/Settings/AuditLogsView.swift"
        ] {
            let text = try source(path)
            #expect(text.contains(".expandableSearch("), "\(path) is a long list and keeps button-expanded search")
        }
        let modifier = try source("Cloudns/Core/UI/SearchableDismissal.swift")
        #expect(modifier.contains("Image(systemName: AppSymbol.search)"))
        #expect(modifier.contains("Button(\"Cancel\")"))
        #expect(modifier.contains(".onDisappear"))
    }

    @Test func largeTitleRootsPinNavigationBarBackground() throws {
        for path in [
            "Cloudns/Views/Dashboard/DashboardView.swift",
            "Cloudns/Views/Settings/SettingsView.swift",
            "Cloudns/Views/Developer/DeveloperHub/DeveloperHubView.swift"
        ] {
            let text = try source(path)
            #expect(text.contains(".stableNavigationBarBackground()"), "\(path) must pin the bar background")
        }
        // Zones gets it through the expandable-search modifier and Tools
        // pins it directly; both asserted in the five-tab test above.
        let surface = try source("Cloudns/Core/UI/AdaptiveSurface.swift")
        #expect(surface.contains("toolbarBackground(DesignTokens.Colors.page, for: .navigationBar)"))
        #expect(surface.contains("toolbarBackground(.visible, for: .navigationBar)"))
    }

    @Test func stateViewsCoverSafeArea() throws {
        let states = try source("Cloudns/Core/UI/NativeStateModifier.swift")
        #expect(!states.contains(".background(DesignTokens.Colors.page)\n"))
        #expect(states.contains(".background(DesignTokens.Colors.page.ignoresSafeArea())"))
        #expect(states.contains(".transaction { $0.animation = nil }"))
    }

    @Test func pushedPagesGetOpaqueBackgroundAndStableBounce() throws {
        let manager = try source("Cloudns/Core/Navigation/NavigationAppearanceManager.swift")
        #expect(manager.contains("view.backgroundColor = DesignTokens.Colors.pageUIColor"))
        #expect(manager.contains("alwaysBounceVertical = false"))
        // Loading-first pages build their list after viewWillAppear, so the
        // stabilisation must run again once the transition has finished.
        #expect(manager.contains("cloudns_minimalBack_viewDidAppear"))
    }

    @Test func fiveTabRootsShareOneTopLayout() throws {
        // One rule for every tab root: large title, bar painted the grouped
        // background with no seam, content starting Spacing.md below the
        // title, and no resident search field anywhere. Domains is the one
        // long user list, so it alone gets the search button; Platform and
        // Tools are fixed catalogs, Dashboard an overview, Settings a menu.
        let zones = try source("Cloudns/Views/Zones/ZonesListView.swift")
        #expect(zones.contains(".expandableSearch("))
        for path in [
            "Cloudns/Views/Dashboard/DashboardView.swift",
            "Cloudns/Views/Developer/DeveloperHub/DeveloperHubView.swift",
            "Cloudns/Views/Tools/NetworkToolsView.swift",
            "Cloudns/Views/Settings/SettingsView.swift"
        ] {
            let text = try source(path)
            #expect(!text.contains("expandableSearch"), "\(path) must not carry search")
            #expect(text.contains(".stableNavigationBarBackground()"), "\(path) must pin the bar background")
        }
        // Every tab root is a unified card page; the shared top spacing
        // (Spacing.md under the title) lives in UnifiedCardPage itself.
        for path in [
            "Cloudns/Views/Dashboard/DashboardView.swift",
            "Cloudns/Views/Zones/ZonesListView.swift",
            "Cloudns/Views/Developer/DeveloperHub/DeveloperHubView.swift",
            "Cloudns/Views/Tools/NetworkToolsView.swift",
            "Cloudns/Views/Settings/SettingsView.swift"
        ] {
            let text = try source(path)
            #expect(text.contains("UnifiedCardPage"), "\(path) must use the unified card page")
            #expect(text.contains(".stableNavigationBarBackground()"), "\(path) must pin the bar background")
        }
        let card = try source("Cloudns/Core/UI/UnifiedCard.swift")
        #expect(card.contains(".padding(.top, DesignTokens.Spacing.md)"), "UnifiedCardPage must pad with the shared top spacing")
    }

    @Test func customColorPickerIsBottomSheetWithDoneButton() throws {
        // The bare system picker could only be swiped away. It is now a
        // bottom sheet with an explicit Done in the confirmation position.
        let picker = try source("Cloudns/Views/Settings/ThemeColorPickerView.swift")
        #expect(picker.contains(".presentationDetents([.fraction(0.75), .large])"))
        #expect(picker.contains("ToolbarItem(placement: .confirmationAction)"))
        #expect(picker.contains("Button(\"Done\") { dismiss() }"))
    }

    @Test func everyGroupedListPagePaintsOpaqueBackground() throws {
        // The first fix only patched the 12 pages that already had a
        // background; direct destinations without one (Email Routing,
        // Scrape Shield, Advanced) kept showing the previous page through.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let views = root.appendingPathComponent("Cloudns/Views")
        let files = FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        var offenders: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated()
                where line.contains(".listStyle(.insetGrouped)") {
                let next = index + 1 < lines.count ? lines[index + 1] : ""
                if !next.contains(".background(") {
                    offenders.append(file.lastPathComponent)
                }
            }
        }
        #expect(offenders.isEmpty, "grouped lists without opaque background: \(offenders)")
    }
}
