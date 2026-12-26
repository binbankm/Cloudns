//
//  ToolsAndDashboardTests.swift
//  CloudnsTests
//
//  Batch 2 redesign: Tools tab usage log and search, shared page components.
//

@testable import Cloudns
import Foundation
import Testing

// MARK: - Tool usage log

@Suite("Tool Usage Log Tests")
@MainActor
struct ToolUsageLogTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test("Most recently opened tools come first and counts add up")
    func testRecentOrder() {
        var log = ToolUsageLog()
        log.record("dnsDig", at: start)
        log.record("whois", at: start.addingTimeInterval(10))
        log.record("dnsDig", at: start.addingTimeInterval(20))
        #expect(log.recent(limit: 4) == ["dnsDig", "whois"])
        #expect(log.count(for: "dnsDig") == 2)
        #expect(log.count(for: "cidrCalc") == 0)
        #expect(log.recent(limit: 1) == ["dnsDig"])
        #expect(log.recent(limit: 0).isEmpty)
    }

    @Test("Empty IDs are ignored")
    func testEmptyId() {
        var log = ToolUsageLog()
        log.record("", at: start)
        #expect(log.isEmpty)
    }

    @Test("Fallback fills up without duplicates")
    func testFallback() {
        var log = ToolUsageLog()
        log.record("whois", at: start)
        #expect(log.recent(limit: 3, fillingWith: ["dnsDig", "whois", "cfTrace", "cidrCalc"]) == ["whois", "dnsDig", "cfTrace"])
        #expect(ToolUsageLog().recent(limit: 2, fillingWith: ["a", "b", "c"]) == ["a", "b"])
    }

    @Test("Log survives a JSON round trip with snake_case keys")
    func testCoding() throws {
        var log = ToolUsageLog()
        log.record("cfTrace", at: start)
        let data = try JSONEncoder().encode(log)
        #expect(String(data: data, encoding: .utf8)?.contains("last_used") == true)
        #expect(try JSONDecoder().decode(ToolUsageLog.self, from: data) == log)
    }

    @Test("Store saves, reloads and clears through UserDefaults")
    func testStore() throws {
        let suite = "ToolUsageLogTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ToolUsageStore(defaults: defaults)
        store.record("whois", at: start)
        #expect(ToolUsageStore(defaults: defaults).log.recent(limit: 4) == ["whois"])
        store.clear()
        #expect(ToolUsageStore(defaults: defaults).log.isEmpty)
    }
}

// MARK: - Tool catalog

@Suite("Diagnostic Tool Catalog Tests")
@MainActor
struct DiagnosticToolCatalogTests {
    private typealias Tool = NetworkToolsView.DiagnosticToolType

    @Test("Every tool sits in exactly one group, groups keep the old order")
    func testGroups() {
        let grouped = NetworkToolsView.DiagnosticToolGroup.allCases.flatMap(\.tools)
        #expect(grouped.count == Tool.allCases.count)
        #expect(Set(grouped) == Set(Tool.allCases))
        #expect(NetworkToolsView.DiagnosticToolGroup.edge.tools == [.cfTrace, .dnsDig, .httpHeader, .certInspect])
        #expect(NetworkToolsView.DiagnosticToolGroup.probing.tools == [.dnsPropagation, .edgeLatency])
    }

    @Test("Search matches IDs and keywords, ignores case and spaces")
    func testSearch() {
        #expect(Tool.matching("").count == Tool.allCases.count)
        #expect(Tool.matching("   ").count == Tool.allCases.count)
        #expect(Tool.matching("WHOIS").contains(.whois))
        #expect(Tool.matching("jitter") == [.edgeLatency])
        #expect(Tool.matching("zzzz-no-such-tool").isEmpty)
    }

    @Test("Stored IDs map back to tools and unknown IDs are dropped")
    func testIds() {
        #expect(Tool.tools(from: ["whois", "gone", "dnsDig"]) == [.whois, .dnsDig])
        #expect(Tool.defaultShortcuts.count == 4)
        #expect(Set(Tool.defaultShortcuts).count == 4)
    }
}
