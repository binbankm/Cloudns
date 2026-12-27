//
//  WidgetAndTemplateTests.swift
//  CloudnsTests
//
//  Widget data sharing in re-signed builds (2026-12-25 device report: the domain picker kept showing
//  "Loading…") and the batch-1 page template components.
//

@testable import Cloudns
import Foundation
import Testing
import UIKit

// MARK: - App Group resolution

@Suite("Shared App Group Tests")
struct SharedAppGroupTests {
    @Test("The project's own group wins when its container opens")
    func testDefaultGroupFirst() {
        let found = SharedAppGroup.resolve(profileGroups: ["group.com.lbyan.Cloudns.ABCDE12345"]) { _ in true }
        #expect(found == SharedAppGroup.defaultIdentifier)
    }

    @Test("A signer's renamed group is used when the original isn't granted")
    func testRenamedGroup() {
        let renamed = "group.com.lbyan.Cloudns.ABCDE12345"
        let found = SharedAppGroup.resolve(profileGroups: ["group.other.app", renamed]) { $0 == renamed || $0 == "group.other.app" }
        #expect(found == renamed, "groups that still name the app come before unrelated ones")
    }

    @Test("Wildcards are skipped and no usable group means nil")
    func testNoGroup() {
        #expect(SharedAppGroup.resolve(profileGroups: ["group.*"]) { _ in true } == SharedAppGroup.defaultIdentifier)
        #expect(SharedAppGroup.resolve(profileGroups: ["group.*", "group.x"]) { _ in false } == nil)
        #expect(SharedAppGroup.resolve(profileGroups: []) { _ in false } == nil)
    }

    @Test("Groups are read from the plist inside an embedded provisioning profile")
    func testProfileParsing() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Name</key><string>Cloudns</string>
        <key>Entitlements</key><dict>
        <key>com.apple.security.application-groups</key>
        <array><string>group.com.lbyan.Cloudns.TEAM123</string></array>
        </dict></dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0x00, 0x06, 0x09])
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x82, 0x00, 0x10]))
        #expect(SharedAppGroup.groups(fromProvisioningProfile: data) == ["group.com.lbyan.Cloudns.TEAM123"])
        #expect(SharedAppGroup.groups(fromProvisioningProfile: Data("not a profile".utf8)).isEmpty)
    }

    @Test("Both targets ask for the App Group and the CI package keeps the entitlements")
    func testEntitlementsShipped() throws {
        for path in ["Cloudns/Cloudns.entitlements", "CloudnsWidgets/CloudnsWidgets.entitlements"] {
            let text = try String(contentsOf: SourceTree.root.appendingPathComponent(path), encoding: .utf8)
            #expect(text.contains(SharedAppGroup.entitlementKey), "\(path)")
            #expect(text.contains(SharedAppGroup.defaultIdentifier), "\(path)")
        }
        // An unsigned build carries no entitlements, so on-device signers had no App Group to register.
        let workflow = try String(contentsOf: SourceTree.root.appendingPathComponent(".github/workflows/ci.yml"), encoding: .utf8)
        #expect(workflow.contains("--entitlements CloudnsWidgets/CloudnsWidgets.entitlements"))
        #expect(workflow.contains("--entitlements Cloudns/Cloudns.entitlements"))
    }

    @Test("The app and widget copies of WidgetSharing.swift are identical")
    func testCopiesMatch() throws {
        let app = try String(contentsOf: SourceTree.root.appendingPathComponent("Cloudns/Core/Storage/WidgetSharing.swift"), encoding: .utf8)
        let widget = try String(contentsOf: SourceTree.root.appendingPathComponent("CloudnsWidgets/WidgetSharing.swift"), encoding: .utf8)
        #expect(app == widget)
    }

    @Test("The app and widget copies of WidgetSnapshotModels.swift are identical")
    func testModelCopiesMatch() throws {
        let app = try String(contentsOf: SourceTree.root.appendingPathComponent("Cloudns/Core/Storage/WidgetSnapshotModels.swift"), encoding: .utf8)
        let widget = try String(contentsOf: SourceTree.root.appendingPathComponent("CloudnsWidgets/WidgetSnapshotModels.swift"), encoding: .utf8)
        #expect(app == widget)
    }
}

// MARK: - Widget notices

@Suite("Widget Notice Tests")
struct WidgetNoticeTests {
    @Test("Notices have distinct ids and text")
    func testNoticeText() {
        #expect(Set(WidgetNotice.allCases.map(\.rawValue)).count == WidgetNotice.allCases.count)
        for notice in WidgetNotice.allCases {
            #expect(!notice.title.isEmpty)
            #expect(!notice.detail.isEmpty)
        }
    }

    @Test("Notice text is in the widget string catalog in all 12 languages")
    func testNoticeTranslations() throws {
        let url = SourceTree.root.appendingPathComponent("CloudnsWidgets/Localizable.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        for notice in WidgetNotice.allCases {
            for key in [notice.titleKey, notice.detailKey] {
                let entry = strings[key] as? [String: Any]
                let languages = (entry?["localizations"] as? [String: Any])?.keys.sorted() ?? []
                #expect(languages.count >= 12, "\(key): \(languages)")
            }
        }
    }

    @Test("Placed widgets explain missing data; the gallery always gets sample data")
    func testWidgetNoticeRule() {
        #expect(WidgetNotice.forWidget(isPreview: true, isSharingAvailable: false, hasData: false) == nil)
        #expect(WidgetNotice.forWidget(isPreview: false, isSharingAvailable: false, hasData: true) == .sharingUnavailable)
        #expect(WidgetNotice.forWidget(isPreview: false, isSharingAvailable: true, hasData: false) == .openAppFirst)
        #expect(WidgetNotice.forWidget(isPreview: false, isSharingAvailable: true, hasData: true) == nil)
    }

    @Test("Only the separate picker widget uses App Intents; the static zone widget keeps its kind")
    func testIntentConfigurationIsolated() throws {
        let folder = SourceTree.root.appendingPathComponent("CloudnsWidgets")
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(!files.isEmpty)
        for file in files where file.lastPathComponent != "ZoneSelectionIntent.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("AppIntentConfiguration"), "\(file.lastPathComponent)")
            #expect(!text.contains("AppIntentTimelineProvider"), "\(file.lastPathComponent)")
        }
        let picker = try String(contentsOf: folder.appendingPathComponent("ZoneSelectionIntent.swift"), encoding: .utf8)
        #expect(picker.contains("\"\(PlacedWidgets.zonePickerKind)\""))
        #expect(!picker.contains("\"ZoneOverviewWidget\""), "the picker must not reuse the static widget's kind")
        #expect(!picker.contains("iOS 17.0, *"), "App Intents metadata declares the intent from iOS 17.2")
        let zone = try String(contentsOf: folder.appendingPathComponent("ZoneOverviewWidget.swift"), encoding: .utf8)
        #expect(zone.contains("StaticConfiguration(kind: kind"))
        #expect(zone.contains("\"ZoneOverviewWidget\""))
        let bundle = try String(contentsOf: folder.appendingPathComponent("CloudnsWidgetsBundle.swift"), encoding: .utf8)
        #expect(bundle.contains("iOSApplicationExtension 17.2"))
    }

    @Test("The widget never reads credentials or the network")
    func testWidgetIsOffline() throws {
        let folder = SourceTree.root.appendingPathComponent("CloudnsWidgets")
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for banned in ["SecItemCopyMatching", "SecItemAdd", "kSecClass", "KeychainHelper", "import Security",
                           "URLSession", "URLRequest", "import Network", "NWConnection", "AnalyticsService", "CloudflareAPI"] {
                #expect(!text.contains(banned), "\(file.lastPathComponent): \(banned)")
            }
        }
    }

    @Test("Keychain items use the app's default access group, so any signing method can read them")
    func testNoFixedKeychainGroup() throws {
        let helper = SourceTree.root.appendingPathComponent("Cloudns/Core/Security/KeychainHelper.swift")
        let text = try String(contentsOf: helper, encoding: .utf8)
        #expect(!text.contains("kSecAttrAccessGroup"))
    }
}

// MARK: - Page template components (batch 1)

@Suite("Page Template Tests")
@MainActor
struct PageTemplateTests {
    @Test("Card grids use two columns on iPhone and up to four on iPad")
    func testColumns() {
        #expect(CardGridLayout.columns(itemCount: 4, isRegularWidth: false) == 2)
        #expect(CardGridLayout.columns(itemCount: 4, isRegularWidth: true) == 4)
        #expect(CardGridLayout.columns(itemCount: 10, isRegularWidth: true) == 4)
        #expect(CardGridLayout.columns(itemCount: 1, isRegularWidth: false) == 1)
        #expect(CardGridLayout.columns(itemCount: 0, isRegularWidth: false) == 1)
    }

    @Test("Rows keep order and put the remainder last")
    func testRows() {
        #expect(CardGridLayout.rows([1, 2, 3, 4, 5], columns: 2) == [[1, 2], [3, 4], [5]])
        #expect(CardGridLayout.rows([Int](), columns: 2).isEmpty)
    }

    @Test("Header cards cap chips at three and shortcuts at four")
    func testHeaderLimits() {
        #expect(ResourceHeaderCard.visible([1, 2, 3, 4, 5], limit: ResourceHeaderCard.maxBadges) == [1, 2, 3])
        #expect(ResourceHeaderCard.visible([1, 2, 3, 4, 5], limit: ResourceHeaderCard.maxActions) == [1, 2, 3, 4])
        #expect(ResourceHeaderCard.visible([1], limit: 0).isEmpty)
    }

    @Test("A stat that couldn't load shows a dash, not a made-up zero")
    func testMissingStat() {
        #expect(StatTile.displayValue(nil) == StatTile.missingValue)
        #expect(StatTile.displayValue("") == StatTile.missingValue)
        #expect(StatTile.displayValue("1.2K") == "1.2K")
    }

    @Test("Spacing tokens keep the 44 pt tap target")
    func testTapTarget() {
        #expect(DesignTokens.Touch.minimum >= 44)
    }

    @Test("Settings appearance row uses the half-filled glyph; the widgets row symbol exists")
    func testDecidedIcons() {
        // Half light / half dark: the colour-scheme row covers system, light and dark,
        // so it is the one decided glyph that keeps its filled half.
        #expect(AppSymbol.appearance == "circle.lefthalf.filled")
        #expect(UIImage(systemName: AppSymbol.appearance) != nil)
        #expect(UIImage(systemName: AppSymbol.widgets) != nil)
    }

    @Test("Live log play/pause uses the toolbar tint, not a status color")
    func testTailButtonTint() throws {
        let text = try String(
            contentsOf: SourceTree.root.appendingPathComponent("Cloudns/Views/Developer/Compute/Workers/WorkerTailView.swift"),
            encoding: .utf8
        )
        let lines = text.components(separatedBy: "\n")
        let index = try #require(lines.firstIndex { $0.contains("AppSymbol.pause : AppSymbol.resume") })
        #expect(!lines[index + 1].contains("foregroundStyle"))
    }
}
