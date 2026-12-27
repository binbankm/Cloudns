//
//  WidgetZonePickerTests.swift
//  CloudnsTests
//
//  The iOS 17.2+ domain picker of the zone widget: which domains it offers and what a configured
//  widget shows. A configured widget must always show a real domain or a notice, never a placeholder.
//

@testable import Cloudns
import Foundation
import Testing

@Suite("Widget Zone Picker Tests")
struct WidgetZonePickerTests {
    private func snapshot(_ id: String, name: String? = nil) -> ZoneWidgetSnapshot {
        ZoneWidgetSnapshot(id: id, name: name ?? "\(id).com", status: "active", isProxied: true, lastUpdated: Date(timeIntervalSince1970: 1))
    }

    @Test("Favourites come first, then recent domains, without duplicates, placeholders or more than ten")
    func testChoiceOrder() {
        let ids = WidgetZoneChoices.ids(favorites: ["fav1", "r1"], recents: ["r1", "placeholder-zone-id", "r2", ""])
        #expect(ids == ["fav1", "r1", "r2"])
        let many = (0 ..< 30).map { "zone\($0)" }
        #expect(WidgetZoneChoices.ids(favorites: many, recents: many).count == WidgetZoneChoices.limit)
        #expect(WidgetZoneChoices.ids(favorites: [], recents: []).isEmpty)
    }

    @Test("The picker list is never empty and notice rows carry placeholder ids")
    func testPickerRows() {
        let noSharing = WidgetZoneChoices.pickerRows(isSharingAvailable: false, choices: [ZoneWidgetDirectoryEntry(id: "a", name: "a.com")])
        #expect(noSharing.map(\.id) == [WidgetNotice.sharingUnavailable.rawValue])
        let empty = WidgetZoneChoices.pickerRows(isSharingAvailable: true, choices: [ZoneWidgetDirectoryEntry(id: "preview-zone", name: "x")])
        #expect(empty.map(\.id) == [WidgetNotice.openAppFirst.rawValue])
        #expect(empty.allSatisfy { !WidgetIdentifier.isUsable($0.id) })
        let real = WidgetZoneChoices.pickerRows(isSharingAvailable: true, choices: [ZoneWidgetDirectoryEntry(id: "a", name: "a.com")])
        #expect(real.map(\.id) == ["a"])
    }

    @Test("A chosen domain with a snapshot is shown")
    func testResolveChosen() {
        let saved = ["a": snapshot("a"), "b": snapshot("b")]
        let result = WidgetZoneChoices.resolve(choiceId: "b", isSharingAvailable: true, snapshot: { saved[$0] }, latest: saved["a"])
        #expect(result.snapshot?.id == "b")
        #expect(result.notice == nil)
    }

    @Test("No choice, a notice row, an unknown id or a missing snapshot follow the domain synced last")
    func testResolveFallsBackToLatest() {
        let saved = ["a": snapshot("a")]
        for choice in [nil, WidgetNotice.openAppFirst.rawValue, WidgetNotice.sharingUnavailable.rawValue, "unknown", "placeholder-zone-id"] {
            let result = WidgetZoneChoices.resolve(choiceId: choice, isSharingAvailable: true, snapshot: { saved[$0] }, latest: saved["a"])
            #expect(result.snapshot?.id == "a", "\(choice ?? "nil")")
            #expect(result.notice == nil)
        }
    }

    @Test("Without any real snapshot the widget explains why instead of showing a placeholder")
    func testResolveNotice() {
        let none = WidgetZoneChoices.resolve(choiceId: "a", isSharingAvailable: true, snapshot: { _ in nil }, latest: nil)
        #expect(none.snapshot == nil)
        #expect(none.notice == .openAppFirst)
        let placeholderLatest = WidgetZoneChoices.resolve(choiceId: nil, isSharingAvailable: true, snapshot: { _ in nil },
                                                          latest: snapshot("placeholder-zone-id"))
        #expect(placeholderLatest.snapshot == nil)
        #expect(placeholderLatest.notice == .openAppFirst)
        let noSharing = WidgetZoneChoices.resolve(choiceId: "a", isSharingAvailable: false, snapshot: { _ in snapshot("a") }, latest: snapshot("a"))
        #expect(noSharing.snapshot == nil)
        #expect(noSharing.notice == .sharingUnavailable)
    }

    @Test("Starring adds to the front and starring again removes")
    func testFavoriteToggle() {
        #expect(FavoriteZonesManager.toggled([], zoneId: "a", limit: 3) == ["a"])
        #expect(FavoriteZonesManager.toggled(["a"], zoneId: "b", limit: 3) == ["b", "a"])
        #expect(FavoriteZonesManager.toggled(["b", "a"], zoneId: "a", limit: 3) == ["b"])
        #expect(FavoriteZonesManager.toggled(["c", "b", "a"], zoneId: "d", limit: 3) == ["d", "c", "b"])
    }
}
