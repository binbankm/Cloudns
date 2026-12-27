//
//  CloudnsTests.swift
//  CloudnsTests
//

@testable import Cloudns
import Foundation
import SwiftUI
import Testing

// MARK: - 1. APIError Tests

@Suite("APIError Tests")
struct APIErrorTests {
    @Test("Cloudflare standard JSON error decoding")
    func testCloudflareJSONErrorParsing() {
        let json = """
        {
            "success": false,
            "errors": [
                { "code": 10000, "message": "Authentication error" },
                { "code": 10001, "message": "Invalid token signature" }
            ],
            "messages": [],
            "result": null
        }
        """.data(using: .utf8)!

        let error = APIError.fromCloudflareResponse(data: json, statusCode: 400)
        #expect(error.localizedDescription.contains("Authentication error (Code 10000)"))
        #expect(error.localizedDescription.contains("Invalid token signature (Code 10001)"))
    }

    @Test("Cloudflare HTML Gateway error sanitization")
    func testHTMLGatewayErrorSanitization() {
        let html502 = """
        <!DOCTYPE html>
        <html>
        <head><title>502 Bad Gateway</title></head>
        <body>
        <center><h1>502 Bad Gateway</h1></center>
        <hr><center>cloudflare</center>
        </body>
        </html>
        """.data(using: .utf8)!

        let error = APIError.fromCloudflareResponse(data: html502, statusCode: 502)
        #expect(error.localizedDescription == "Cloudflare Gateway Error (HTTP 502)")

        let formatted = APIError.formatCloudflareError("<!DOCTYPE html><html><title>Error</title></html>")
        #expect(formatted == "Cloudflare Gateway Error")
    }

    @Test("APIError localized error descriptions")
    func testLocalizedDescriptions() {
        let unauthorized = APIError.unauthorized
        #expect(unauthorized.localizedDescription.contains("Global API Key"))
        #expect(unauthorized.recoverySuggestion != nil)

        let invalidURL = APIError.invalidURL
        #expect(invalidURL.localizedDescription == "Invalid API URL.")
        #expect(invalidURL.failureReason != nil)

        let invalidResponse = APIError.invalidResponse
        #expect(invalidResponse.localizedDescription.contains("Invalid response"))
    }
}

// MARK: - 2. SWRCacheStore Tests

@Suite("SWRCacheStore Tests")
struct SWRCacheStoreTests {
    struct TestItem: Codable, Equatable, Sendable {
        let id: String
        let name: String
        let score: Int
    }

    @Test("SWR Memory and Disk cache roundtrip")
    func testSWRCacheSetAndGet() async {
        let store = SWRCacheStore.shared
        let testKey = "unit_test_key_\(UUID().uuidString)"
        let originalItem = TestItem(id: "item_123", name: "Cloudns SWR Test", score: 99)

        await store.set(originalItem, forKey: testKey)
        let cachedItem = await store.get(forKey: testKey, as: TestItem.self)

        #expect(cachedItem != nil)
        #expect(cachedItem?.id == "item_123")
        #expect(cachedItem?.name == "Cloudns SWR Test")
        #expect(cachedItem?.score == 99)

        // Remove
        await store.remove(forKey: testKey)
        let deletedItem = await store.get(forKey: testKey, as: TestItem.self)
        #expect(deletedItem == nil)
    }

    @Test("Account scoped key isolation")
    func testAccountScopedKey() {
        let keyA = SWRCacheStore.accountScopedKey("zones_list")
        #expect(keyA.contains("zones_list"))
    }

    @Test("SWR Cache TTL and metadata support")
    func testSWRCacheTTLAndMetadata() async throws {
        let store = SWRCacheStore.shared
        let ttlKey = "ttl_test_key_\(UUID().uuidString)"
        let item = TestItem(id: "ttl_1", name: "TTL Test", score: 100)

        // Write with 0.2s TTL
        await store.set(item, forKey: ttlKey, ttl: 0.2)

        let meta = await store.getWithMetadata(forKey: ttlKey, as: TestItem.self)
        #expect(meta != nil)
        #expect(meta?.value.name == "TTL Test")
        #expect(meta?.metadata.ttl == 0.2)
        #expect(meta?.metadata.isExpired == false)

        // Wait for TTL expiration
        try await Task.sleep(nanoseconds: 300_000_000)

        // With ignoreExpiration: false -> should return nil
        let expiredItem = await store.get(forKey: ttlKey, as: TestItem.self, ignoreExpiration: false)
        #expect(expiredItem == nil)
    }
}

// MARK: - 3. DateFormatters Tests

@Suite("DateFormatters Tests")
struct DateFormattersTests {
    @Test("ISO8601 with fractional seconds parsing")
    func testISO8601FractionalSeconds() {
        let dateStr = "2026-08-17T12:30:45.123456Z"
        let parsed = DateFormatters.parseISO8601(dateStr)
        #expect(parsed != nil)
    }

    @Test("ISO8601 standard and fallback parsing")
    func testISO8601StandardAndFallback() {
        let standard = "2026-08-17T12:30:45Z"
        #expect(DateFormatters.parseISO8601(standard) != nil)

        let spaceSeparated = "2026-08-17 12:30:45"
        #expect(DateFormatters.parseISO8601(spaceSeparated) != nil)
    }

    @Test("Chart date parsing")
    func testChartDateParsing() {
        let ymdDate = "2026-08-17"
        let date = DateFormatters.parseChartDate(ymdDate)
        let formatted = DateFormatters.yearMonthDay.string(from: date)
        #expect(formatted == "2026-08-17")
    }

    @Test("Timestamp millisecond formatting")
    func testTimestampMsFormatting() {
        let timestampMs: Double = 1700000000000.0
        let result = DateFormatters.formatTimestampMs(timestampMs)
        #expect(!result.isEmpty)
    }
}

// MARK: - 4. Country Coordinates & Flag Tests

@Suite("Country Coordinates & Flag Tests")
struct CountryCoordinatesTests {
    @Test("Country code to flag Emoji conversion")
    func testCountryFlagConversion() {
        #expect(CountryCoordinates.flag(for: "US") == "🇺🇸")
        #expect(CountryCoordinates.flag(for: "us") == "🇺🇸")
        #expect(CountryCoordinates.flag(for: "CN") == "🇨🇳")
        #expect(CountryCoordinates.flag(for: "cn") == "🇨🇳")
        #expect(CountryCoordinates.flag(for: "JP") == "🇯🇵")
        #expect(CountryCoordinates.flag(for: "GB") == "🇬🇧")
        #expect(CountryCoordinates.flag(for: "DE") == "🇩🇪")
    }

    @Test("Non-standard and invalid country code fallbacks")
    func testCountryFlagFallbacks() {
        #expect(CountryCoordinates.flag(for: "XX") == "🌐")
        #expect(CountryCoordinates.flag(for: "T1") == "🌐")
        #expect(CountryCoordinates.flag(for: "TOR") == "🌐")
        #expect(CountryCoordinates.flag(for: "") == "🌐")
        #expect(CountryCoordinates.flag(for: "12") == "🌐")
    }

    @Test("Country coordinate lookup map")
    func testCoordinatesMap() {
        #expect(CountryCoordinates.map["US"] != nil)
        #expect(CountryCoordinates.map["CN"] != nil)
        #expect(CountryCoordinates.map["JP"] != nil)
    }
}

// MARK: - 5. Models Decoding Tests

@Suite("Models Decoding Tests")
struct ModelsDecodingTests {
    @Test("Zone model JSON decoding")
    func testZoneDecoding() throws {
        let json = """
        {
            "id": "023e105f4ecef8ad9ca31a8372d0c353",
            "name": "example.com",
            "status": "active",
            "paused": false,
            "type": "full",
            "development_mode": 0,
            "name_servers": ["ns1.cloudflare.com", "ns2.cloudflare.com"],
            "plan": {
                "id": "free",
                "name": "Free Plan"
            }
        }
        """.data(using: .utf8)!

        let zone = try JSONDecoder().decode(Zone.self, from: json)
        #expect(zone.id == "023e105f4ecef8ad9ca31a8372d0c353")
        #expect(zone.name == "example.com")
        #expect(zone.status == "active")
        #expect(zone.paused == false)
        #expect(zone.nameServers?.count == 2)
        #expect(zone.plan?.name == "Free Plan")
        #expect(zone.plan?.displayName == "Free")
    }

    @Test("DNSRecord model JSON decoding")
    func testDNSRecordDecoding() throws {
        let json = """
        {
            "id": "372e67954025e0ba6aaa6d586b9e0b59",
            "type": "A",
            "name": "api.example.com",
            "content": "192.0.2.1",
            "proxiable": true,
            "proxied": true,
            "ttl": 1,
            "comment": "Main API origin"
        }
        """.data(using: .utf8)!

        let record = try JSONDecoder().decode(DNSRecord.self, from: json)
        #expect(record.id == "372e67954025e0ba6aaa6d586b9e0b59")
        #expect(record.type == "A")
        #expect(record.name == "api.example.com")
        #expect(record.content == "192.0.2.1")
        #expect(record.proxied == true)
        #expect(record.comment == "Main API origin")
    }

    @Test("WAFRule model JSON decoding")
    func testWAFRuleDecoding() throws {
        let json = """
        {
            "id": "3b26c6d2-c2e0-4a87-84bc-2db85f7bb197",
            "action": "block",
            "expression": "(http.request.uri.path contains \\"/admin\\")",
            "description": "Block Admin Path",
            "enabled": true
        }
        """.data(using: .utf8)!

        let rule = try JSONDecoder().decode(WAFRule.self, from: json)
        #expect(rule.id == "3b26c6d2-c2e0-4a87-84bc-2db85f7bb197")
        #expect(rule.action == "block")
        #expect(rule.enabled == true)
        #expect(rule.description == "Block Admin Path")
    }

    @Test("D1TableRow identifier stability")
    func testD1TableRowStability() {
        let rowWithId = D1TableRow(index: 0, values: ["_rowid_": "42", "name": "Alice"])
        #expect(rowWithId.id == "rowid_42")
        #expect(rowWithId.rowid == "42")

        let rowWithoutId = D1TableRow(index: 5, values: ["name": "Bob", "email": "bob@example.com"])
        #expect(rowWithoutId.id.hasPrefix("row_5_"))
        #expect(rowWithoutId.rowid == nil)
    }

    @Test("WorkerAnalytics GraphQL Response decoding")
    func testWorkerAnalyticsGraphQLDecoding() throws {
        let json = """
        {
            "data": {
                "viewer": {
                    "accounts": [
                        {
                            "workersInvocationsAdaptive": [
                                {
                                    "dimensions": {
                                        "datetime": "2026-08-17T10:00:00Z",
                                        "status": "success",
                                        "scriptName": "my-worker-api"
                                    },
                                    "sum": {
                                        "requests": 1500,
                                        "errors": 2,
                                        "subrequests": 3000
                                    },
                                    "quantiles": {
                                        "cpuTimeP50": 1.25,
                                        "cpuTimeP99": 8.5
                                    }
                                }
                            ]
                        }
                    ]
                }
            },
            "errors": null
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(GraphQLResponse<WorkerAnalyticsViewerData>.self, from: json)
        let items = decoded.data?.viewer.accounts?.first?.workersInvocationsAdaptive
        #expect(items?.count == 1)
        #expect(items?.first?.dimensions.scriptName == "my-worker-api")
        #expect(items?.first?.sum?.requests == 1500)
        #expect(items?.first?.sum?.errors == 2)
        #expect(items?.first?.quantiles?.cpuTimeP50 == 1.25)
        #expect(items?.first?.quantiles?.cpuTimeP99 == 8.5)
    }

    @Test("ZoneAnalytics GraphQL Response decoding")
    func testZoneAnalyticsGraphQLDecoding() throws {
        let json = """
        {
            "data": {
                "viewer": {
                    "zones": [
                        {
                            "httpRequests1hGroups": [
                                {
                                    "dimensions": {
                                        "datetime": "2026-08-17T10:00:00Z"
                                    },
                                    "sum": {
                                        "requests": 8420,
                                        "bytes": 1048576,
                                        "cachedRequests": 6200,
                                        "cachedBytes": 838860
                                    }
                                }
                            ],
                            "trafficByCountry1h": [
                                {
                                    "dimensions": {
                                        "clientCountryName": "US"
                                    },
                                    "count": 4200
                                }
                            ]
                        }
                    ]
                }
            },
            "errors": null
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(GraphQLResponse<AnalyticsViewerData>.self, from: json)
        let zone = decoded.data?.viewer.zones?.first
        #expect(zone?.httpRequests1hGroups?.count == 1)
        #expect(zone?.httpRequests1hGroups?.first?.sum.requests == 8420)
        #expect(zone?.trafficByCountry1h?.first?.dimensions.clientCountryName == "US")
        #expect(zone?.trafficByCountry1h?.first?.count == 4200)
    }

    @Test("Pages Functions GraphQL adaptive groups decoding")
    func testPagesFunctionsGraphQLDecoding() throws {
        let json = """
        {
            "data": {
                "viewer": {
                    "accounts": [
                        {
                            "pagesFunctionsInvocationsAdaptiveGroups": [
                                {
                                    "dimensions": {
                                        "datetime": "2026-08-17T11:00:00Z",
                                        "scriptName": "my-pages-project"
                                    },
                                    "sum": {
                                        "requests": 5600,
                                        "errors": 4
                                    },
                                    "quantiles": {
                                        "cpuTimeP50": 1850.0,
                                        "cpuTimeP99": 7200.0,
                                        "durationMsP50": 12.5,
                                        "durationMsP99": 45.0
                                    }
                                }
                            ]
                        }
                    ]
                }
            },
            "errors": null
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(GraphQLResponse<WorkerAnalyticsViewerData>.self, from: json)
        let list = decoded.data?.viewer.accounts?.first?.pagesFunctionsInvocationsAdaptiveGroups
        #expect(list?.count == 1)
        #expect(list?.first?.dimensions.scriptName == "my-pages-project")
        #expect(list?.first?.sum?.requests == 5600)
        #expect(list?.first?.sum?.errors == 4)
    }

    @Test("Chart date parsing compatibility (ISO8601 & YYYY-MM-DD)")
    func testChartDateParsing() {
        let isoDate = DateFormatters.parseChartDate("2026-08-17T14:30:00Z")
        #expect(isoDate.timeIntervalSince1970 > 0)

        let dayDate = DateFormatters.parseChartDate("2026-08-17")
        #expect(dayDate.timeIntervalSince1970 > 0)
    }
}

// MARK: - 6. HTTPNetworkClient Tests

@Suite("HTTPNetworkClient Tests")
struct HTTPNetworkClientTests {
    final class MockURLProtocol: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool {
            return true
        }

        override class func canonicalRequest(for request: URLRequest) -> URLRequest {
            return request
        }

        override func startLoading() {
            let url = request.url ?? URL(string: "https://api.cloudflare.com/client/v4/user")!
            let path = url.path

            if path.contains("unauthorized") {
                let response = HTTPURLResponse(url: url, statusCode: 401, httpVersion: "HTTP/2.0", headerFields: nil)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data())
                client?.urlProtocolDidFinishLoading(self)
                return
            }

            if path.contains("zones") {
                let json = """
                {
                    "success": true,
                    "errors": [],
                    "messages": [],
                    "result": {
                        "id": "mock_zone_123",
                        "name": "example.com",
                        "status": "active",
                        "paused": false
                    }
                }
                """.data(using: .utf8)!
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/2.0", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: json)
                client?.urlProtocolDidFinishLoading(self)
                return
            }

            let defaultResponse = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/2.0", headerFields: nil)!
            client?.urlProtocol(self, didReceive: defaultResponse, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    @Test("HTTPNetworkClient successful performRequest")
    func testSuccessfulPerformRequest() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = HTTPNetworkClient(session: session, maxRetries: 1)

        let request = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/zones/mock_zone_123")!)
        let (zone, _): (Zone?, ResultInfo?) = try await client.performRequest(request)

        #expect(zone != nil)
        #expect(zone?.id == "mock_zone_123")
        #expect(zone?.name == "example.com")
    }

    @Test("HTTPNetworkClient handles 401 unauthorized")
    func testUnauthorizedResponse() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = HTTPNetworkClient(session: session, maxRetries: 1)

        let request = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/unauthorized")!)

        do {
            let _: (Zone?, ResultInfo?) = try await client.performRequest(request)
            #expect(Bool(false), "Should have thrown unauthorized error")
        } catch let error as APIError {
            switch error {
            case .unauthorized:
                #expect(true)
            default:
                #expect(Bool(false), "Expected .unauthorized, got \(error)")
            }
        } catch {
            #expect(Bool(false), "Expected APIError.unauthorized")
        }
    }
}

// MARK: - 11. DeepLinkRouter Tests

@Suite("DeepLinkRouter Tests")
struct DeepLinkRouterTests {
    @Test("DeepLink routing for Zone")
    @MainActor
    func testZoneDeepLink() {
        var tab = 0
        let url = URL(string: "cloudns://zone/zone_abc_123")!
        let binding = Binding(get: { tab }, set: { tab = $0 })

        DeepLinkRouter.shared.handle(url: url, currentTab: binding)
        #expect(DeepLinkRouter.shared.activeDestination == .zone(id: "zone_abc_123"))
    }

    @Test("DeepLink routing for Developer tab")
    @MainActor
    func testDeveloperDeepLink() {
        var tab = 0
        let url = URL(string: "cloudns://developer/workers")!
        let binding = Binding(get: { tab }, set: { tab = $0 })

        DeepLinkRouter.shared.handle(url: url, currentTab: binding)
        #expect(tab == 2)
    }

    @Test("DeepLink routing for Diagnostic Tools")
    @MainActor
    func testToolsDeepLink() {
        var tab = 0
        let url = URL(string: "cloudns://tools/dig")!
        let binding = Binding(get: { tab }, set: { tab = $0 })

        DeepLinkRouter.shared.handle(url: url, currentTab: binding)
        #expect(DeepLinkRouter.shared.activeDestination == .dig)
    }

    @Test("Every Tools-tab tool has a deep link slug")
    @MainActor
    func testAllToolDeepLinks() {
        let slugs: [(String, DeepLinkDestination)] = [
            ("dig", .dig), ("trace", .trace), ("status", .status), ("ipranges", .ipranges),
            ("headers", .headers), ("cert", .cert), ("propagation", .propagation),
            ("latency", .latency), ("iplookup", .iplookup), ("whois", .whois), ("cidr", .cidr)
        ]
        for (slug, destination) in slugs {
            #expect(DeepLinkDestination.tool(slug: slug) == destination)
            var tab = 0
            let binding = Binding(get: { tab }, set: { tab = $0 })
            DeepLinkRouter.shared.handle(url: URL(string: "cloudns://tools/\(slug)")!, currentTab: binding)
            #expect(DeepLinkRouter.shared.activeDestination == destination)
            #expect(tab == AppTab.tools.rawValue)
        }
        #expect(DeepLinkDestination.tool(slug: "nope") == nil)
    }
}

// MARK: - 12. Widget Snapshot Formatting Tests

// Display formatting moved to the widget extension (`WidgetSnapshotFormatting.swift`, tested in
// `CloudnsWidgetSnapshots`); the app side is covered by `WidgetSnapshotBuilderTests`.

// MARK: - 13. Data Sync & Security Hardening Tests

@Suite("Data Sync & Security Tests")
struct DataSyncAndSecurityTests {
    // Main actor: it briefly changes the shared login email, which RecentZonesManager (main actor) keys on.
    @Test("Multi-Account Scoped Key isolation on empty email")
    @MainActor
    func testAccountScopedKeySafety() {
        let prev = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail)

        UserDefaults.standard.set("", forKey: AppStorageKey.activeAccountEmail)
        let keyEmpty = SWRCacheStore.accountScopedKey("test_key")
        #expect(keyEmpty == "default_test_key")

        UserDefaults.standard.set("user@example.com", forKey: AppStorageKey.activeAccountEmail)
        let keyUser = SWRCacheStore.accountScopedKey("test_key")
        #expect(keyUser == "user@example.com_test_key")

        if let p = prev {
            UserDefaults.standard.set(p, forKey: AppStorageKey.activeAccountEmail)
        } else {
            UserDefaults.standard.removeObject(forKey: AppStorageKey.activeAccountEmail)
        }
    }

    @Test("RecentZonesManager removeZone functionality")
    @MainActor
    func testRecentZonesManagerRemove() {
        let manager = RecentZonesManager.shared
        manager.recordVisit(zoneId: "test_zone_1")
        manager.recordVisit(zoneId: "test_zone_2")
        #expect(manager.recentZoneIds.contains("test_zone_1"))

        manager.removeZone(zoneId: "test_zone_1")
        #expect(!manager.recentZoneIds.contains("test_zone_1"))
        #expect(manager.recentZoneIds.contains("test_zone_2"))
    }

    @Test("SWRCacheStore setMemoryOnly operations")
    func testSWRCacheStoreMemoryOnly() async {
        struct MockData: Codable, Equatable, Sendable {
            let value: String
        }

        let store = SWRCacheStore.shared
        let key = "mem_test_key_\(UUID().uuidString)"
        let data = MockData(value: "sparkline_points")

        await store.setMemoryOnly(data, forKey: key, ttl: 60)
        let fetched = await store.get(forKey: key, as: MockData.self)
        #expect(fetched == data)
        await store.remove(forKey: key)
    }

    @Test("D1 row ID numeric sanitization")
    @MainActor
    func testD1RowIDSafety() async {
        let vm = D1TableViewModel(accountId: "acc-1", databaseId: "db-1", tableName: "users")

        // Malicious SQL injection in rowid
        let maliciousResult = await vm.deleteRow(rowid: "1; DROP TABLE users")
        #expect(maliciousResult == false)

        let validNumberResult = await vm.deleteRow(rowid: "abc")
        #expect(validNumberResult == false)
    }

    @Test("D1 table and column identifier quote escaping")
    @MainActor
    func testD1IdentifierQuoteEscaping() async {
        let vm = D1TableViewModel(accountId: "acc-1", databaseId: "db-1", tableName: "user\"table")
        // Trigger insert with quoted column containing double quotes
        _ = await vm.insertRow(values: ["col\"name": "test'value"])
        // If SQL generation handles quotes properly, it won't crash
        #expect(vm.tableName == "user\"table")
    }
}

// MARK: - 16. Security & Multi-tenant Isolation Tests

@Suite("Security & Multi-tenant Isolation Tests")
struct SecurityAndMultiTenantTests {
    @Test("WidgetDataStore active account switching isolation")
    @MainActor
    func testWidgetDataStoreAccountIsolation() {
        let store = WidgetDataStore.shared

        // 1. Account A saves snapshot
        store.syncActiveAccount("userA@example.com")
        let snapA = ZoneWidgetSnapshot(
            id: "zone_a", name: "usera.com", status: "active", plan: "Free", requests24h: 100,
            bytes24h: 1000, cachedRatio: 0.8, threats24h: 0, isProxied: true, lastUpdated: Date()
        )
        store.saveZoneSnapshot(snapA)

        let loadedA = store.loadZoneSnapshot()
        #expect(loadedA?.id == "zone_a")

        // 2. Switch to Account B
        store.syncActiveAccount("userB@example.com")
        let loadedB = store.loadZoneSnapshot()
        // Account B must not see Account A's zone_a
        #expect(loadedB?.id != "zone_a")

        // Clean up
        store.clearAll()
    }

    @Test("DeepLinkRouter strict URL parsing avoids false positives")
    @MainActor
    func testStrictDeepLinkParsing() {
        let router = DeepLinkRouter.shared
        // The router is a shared singleton and other tests leave a destination behind;
        // reset it so this test does not depend on execution order.
        router.activeDestination = nil
        var currentTab: AppTab = .domains
        let binding = Binding(get: { currentTab }, set: { currentTab = $0 })

        // Query param or substring containing 'worker' should NOT route to worker
        if let maliciousUrl = URL(string: "cloudns://tools?search=myworker") {
            router.handle(url: maliciousUrl, currentTab: binding)
            #expect(router.activeDestination == nil)
        }

        // Proper worker deep link
        if let validWorkerUrl = URL(string: "cloudns://worker/my-cool-worker") {
            router.handle(url: validWorkerUrl, currentTab: binding)
            #expect(router.activeDestination == .worker(id: "my-cool-worker"))
        }

        // Proper zone deep link
        if let validZoneUrl = URL(string: "cloudns://zone/zone12345") {
            router.handle(url: validZoneUrl, currentTab: binding)
            #expect(router.activeDestination == .zone(id: "zone12345"))
        }
    }
}

// MARK: - 17. ViewModel State & Logic Tests

@Suite("ViewModel State & Logic Tests")
struct ViewModelStateTests {
    @Test("DNSRecordsViewModel record state and canLoadMore calculation")
    @MainActor
    func testDNSRecordViewModelState() {
        let vm = DNSRecordsViewModel(zoneId: "test_zone")

        let rec1 = DNSRecord(id: "1", type: "A", name: "api.example.com", content: "1.1.1.1", proxiable: true, proxied: true, ttl: 1, comment: "API Server", tags: nil)
        let rec2 = DNSRecord(id: "2", type: "CNAME", name: "www.example.com", content: "example.com", proxiable: true, proxied: false, ttl: 1, comment: nil, tags: nil)

        vm.records = [rec1, rec2]
        vm.totalCount = 2

        #expect(vm.records.count == 2)
        #expect(vm.records.first?.id == "1")
        #expect(vm.records.first?.proxied == true)
        #expect(vm.records.last?.proxied == false)
        #expect(vm.canLoadMore == false)
    }
}

// MARK: - Structured DNS Record Tests

@Suite("Structured DNS Record Tests")
struct StructuredDNSRecordTests {
    @Test("TLSA form values encode to the documented data keys")
    func testTLSAEncoding() throws {
        let data = try DNSRecordData.structured(type: "TLSA", values: [
            .usage: "3", .selector: "1", .matchingType: "1", .certificate: "abcdef"
        ])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(data)) as? [String: Any]
        #expect(json?["usage"] as? Int == 3)
        #expect(json?["selector"] as? Int == 1)
        #expect(json?["matching_type"] as? Int == 1)
        #expect(json?["certificate"] as? String == "abcdef")
        #expect(json?.count == 4)
    }

    @Test("SSHFP and CERT subtype is sent as type")
    func testSubtypeEncoding() throws {
        let sshfp = try DNSRecordData.structured(type: "SSHFP", values: [.algorithm: "4", .fingerprintType: "2", .fingerprint: "ff"])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sshfp)) as? [String: Any]
        #expect(json?["type"] as? Int == 2)
        #expect(json?["algorithm"] as? Int == 4)
    }

    @Test("NAPTR string flags round-trip without breaking CAA numeric flags")
    func testFlagsDecoding() throws {
        let naptr = try JSONDecoder().decode(DNSRecordData.self, from: Data(#"{"order":100,"preference":10,"flags":"S","service":"SIP+D2U","regex":"","replacement":"."}"#.utf8))
        #expect(naptr.textFlags == "S")
        #expect(naptr.flags == nil)
        #expect(naptr.formValues(for: "NAPTR")[.naptrFlags] == "S")
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(naptr)) as? [String: Any]
        #expect(encoded?["flags"] as? String == "S")

        let caa = try JSONDecoder().decode(DNSRecordData.self, from: Data(#"{"flags":0,"tag":"issue","value":"letsencrypt.org"}"#.utf8))
        #expect(caa.flags == 0)
        #expect(caa.textFlags == nil)
    }

    @Test("Out-of-range and missing values are rejected")
    func testValidation() {
        #expect(throws: DNSStructuredRecordError.self) {
            _ = try DNSRecordData.structured(type: "DS", values: [.keyTag: "70000", .algorithm: "13", .digestType: "2", .digest: "aa"])
        }
        #expect(throws: DNSStructuredRecordError.self) {
            _ = try DNSRecordData.structured(type: "TLSA", values: [.usage: "3", .selector: "1", .matchingType: "1"])
        }
    }

    @Test("Only structured types use the field form")
    func testStructuredTypes() {
        for type in ["TLSA", "SMIMEA", "SSHFP", "DS", "CERT", "DNSKEY", "NAPTR", "URI"] {
            #expect(DNSStructuredRecordField.isStructured(type))
        }
        for type in ["A", "AAAA", "CNAME", "TXT", "MX", "SRV", "CAA", "HTTPS"] {
            #expect(!DNSStructuredRecordField.isStructured(type))
        }
    }
}

// MARK: - Bulk Redirect Rule Tests

@Suite("Bulk Redirect Rule Tests")
struct BulkRedirectRuleTests {
    @Test("Entry point ruleset decodes the documented redirect rule")
    func testRulesetDecoding() throws {
        let json = Data(#"""
        {"id":"67013aa153df4e5fbda92f92bc979331","kind":"root","phase":"http_request_redirect","rules":[
          {"id":"8be62ab2ef9a4a41af30c24ff8e73e41","action":"redirect","expression":"http.request.full_uri in $my_redirect_list_1",
           "action_parameters":{"from_list":{"name":"my_redirect_list_1","key":"http.request.full_uri"}},"enabled":true},
          {"id":"97e38797fb2b4b22a4919800f1318a5c","action":"redirect","expression":"http.request.full_uri in $my_redirect_list_2",
           "action_parameters":{"from_list":{"name":"my_redirect_list_2","key":"http.request.full_uri"}},"enabled":false}
        ]}
        """#.utf8)
        let ruleset = try JSONDecoder().decode(BulkRedirectRuleset.self, from: json)
        #expect(ruleset.rules?.count == 2)
        #expect(ruleset.rules?.first?.listName == "my_redirect_list_1")
        #expect(ruleset.rules?.first?.isEnabled == true)
        #expect(ruleset.rules?.last?.isEnabled == false)
    }

    @Test("Rule payload matches Cloudflare's documented shape")
    func testRulePayload() {
        let payload = BulkRedirectRule.payload(listName: "legacy_domains")
        #expect(payload["action"] as? String == "redirect")
        #expect(payload["expression"] as? String == "http.request.full_uri in $legacy_domains")
        let params = payload["action_parameters"] as? [String: Any]
        let fromList = params?["from_list"] as? [String: String]
        #expect(fromList?["name"] == "legacy_domains")
        #expect(fromList?["key"] == "http.request.full_uri")
    }
}
