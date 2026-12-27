//
//  ZoneFeatureCatalogTests.swift
//  CloudnsTests
//
//  Batch 2 redesign: zone page feature groups and plan folding.
//

@testable import Cloudns
import Foundation
import Testing

@Suite("Zone Feature Catalog Tests")
@MainActor
struct ZoneFeatureCatalogTests {
    @Test("Every settings page belongs to exactly one of nine groups")
    func testGroupsCoverEveryPage() {
        #expect(ZoneFeatureGroup.allCases.count == 9)
        let grouped = ZoneFeatureGroup.allCases.flatMap(\.features)
        #expect(grouped.count == ZoneFeature.allCases.count)
        #expect(Set(grouped) == Set(ZoneFeature.allCases))
    }

    @Test("Single-page groups open their page directly")
    func testSingleFeatureGroups() {
        // Analytics holds Traffic and Logpush, so it opens the group page.
        #expect(ZoneFeatureGroup.analytics.singleFeature == nil)
        #expect(ZoneFeatureGroup.analytics.features == [.traffic, .logpush])
        #expect(ZoneFeatureGroup.email.singleFeature == .emailRouting)
        #expect(ZoneFeatureGroup.content.singleFeature == .scrapeShield)
        #expect(ZoneFeatureGroup.advanced.singleFeature == .advanced)
        #expect(ZoneFeatureGroup.dns.singleFeature == nil)
        #expect(ZoneFeatureGroup.security.singleFeature == nil)
    }

    @Test("An unknown plan never folds anything")
    func testUnknownPlanFoldsNothing() {
        for group in ZoneFeatureGroup.allCases {
            #expect(group.notIncludedFeatures(tier: .unknown).isEmpty)
            #expect(group.includedFeatures(tier: .unknown) == group.features)
        }
    }

    @Test("Free folds Health Checks and the Load Balancing add-on stays listed with its badge")
    func testFreePlanFolding() {
        #expect(ZoneFeatureGroup.security.notIncludedFeatures(tier: .free) == [.healthChecks])
        #expect(!ZoneFeatureGroup.security.includedFeatures(tier: .free).contains(.healthChecks))
        // A paid add-on can be bought on any plan, so it isn't folded.
        #expect(ZoneFeatureGroup.network.notIncludedFeatures(tier: .free).isEmpty)
        #expect(ZoneFeatureGroup.security.notIncludedFeatures(tier: .pro).isEmpty)
        #expect(ZoneFeatureGroup.security.notIncludedFeatures(tier: .enterprise).isEmpty)
    }

    @Test("Search matches the English title and subtitle")
    func testSearch() {
        #expect(ZoneFeature.caching.matches("cache"))
        #expect(ZoneFeature.records.matches("  CNAME "))
        #expect(!ZoneFeature.records.matches("zzz-no-match"))
        #expect(ZoneFeature.records.matches(""))
        #expect(ZoneSettingsSections.hasResults(for: "cache"))
        #expect(!ZoneSettingsSections.hasResults(for: "zzz-no-match"))
    }

    @Test("UI test identifiers stay unique")
    func testUniqueIcons() {
        let icons = ZoneFeature.allCases.map(\.icon)
        #expect(Set(icons).count == icons.count)
    }
}
