@testable import Cloudns
import CryptoKit
import Foundation
import Testing

// MARK: - Leftover fixes (AI Gateway, Access, load balancer, Custom Error assets, R2, Health Checks,

// Page Shield, delete errors, Increase Contrast, Origin CA)

@Suite("AI Gateway refresh after save")
struct AIGatewayRawTests {
    @Test("PUT result builds the gateway with the saved collect_logs value")
    func buildsFromRaw() {
        let raw: JSONValue = .object([
            "id": .string("main-gateway"), "name": .string("main-gateway"),
            "collect_logs": .bool(false), "created_on": .string("2025-12-01T00:00:00Z")
        ])
        let gateway = AIGateway(raw: raw)
        #expect(gateway?.id == "main-gateway")
        #expect(gateway?.collectLogs == false)
        #expect(AIGateway(raw: .object(["name": .string("x")])) == nil)
    }
}

@Suite("Access reusable policy editing")
struct AccessReusablePolicyTests {
    @Test("Reusable payload drops precedence and keeps the documented fields")
    func reusablePayload() {
        let raw: JSONValue = .object([
            "id": .string("p1"), "name": .string("Staff"), "decision": .string("allow"),
            "precedence": .number(3), "reusable": .bool(true), "app_count": .number(4),
            "include": .array([.object(["email": .object(["email": .string("a@example.com")])])])
        ])
        var draft = AccessPolicyDraft(raw: raw)
        draft.isReusable = true
        #expect(draft.appCount == 4)
        let body = draft.reusablePayload()
        #expect(body["precedence"] == nil)
        #expect(body["name"]?.stringValue == "Staff")
        #expect(body["decision"]?.stringValue == "allow")
        #expect(body["include"]?.arrayValue?.isEmpty == false)
        #expect(body["id"] == nil)
    }
}

@Suite("Load balancer header affinity and region pools")
struct LoadBalancerEditPayloadTests {
    @Test("Header names are trimmed and de-duplicated case-insensitively")
    func cleanHeaders() {
        #expect(LoadBalancerEditPayload.cleanHeaders([" x-user ", "", "X-User", "x-tenant"]) == ["x-user", "x-tenant"])
    }

    @Test("Header affinity needs at least one header")
    func affinityValidity() {
        #expect(!LoadBalancerEditPayload.isAffinityValid(affinity: "header", headers: ["  "]))
        #expect(LoadBalancerEditPayload.isAffinityValid(affinity: "header", headers: ["x-user"]))
        #expect(LoadBalancerEditPayload.isAffinityValid(affinity: "cookie", headers: []))
    }

    @Test("Header affinity replaces headers, keeps other attributes and resets sticky failover")
    func attributes() {
        let original = LBSessionAffinityAttributes(
            drainDuration: 60, headers: nil, requireAllHeaders: nil,
            samesite: "Lax", secure: "Always", zeroDowntimeFailover: "sticky"
        )
        let out = LoadBalancerEditPayload.attributes(original: original, affinity: "header",
                                                     headers: ["x-user", "X-USER"], requireAllHeaders: true)
        #expect(out?.headers == ["x-user"])
        #expect(out?.requireAllHeaders == true)
        #expect(out?.drainDuration == 60)
        #expect(out?.samesite == "Lax")
        #expect(out?.zeroDowntimeFailover == "temporary")
        let cookie = LoadBalancerEditPayload.attributes(original: original, affinity: "cookie",
                                                        headers: ["x"], requireAllHeaders: false)
        #expect(cookie == original)
    }

    @Test("Region pools drop empty regions and deleted pools")
    func regionPools() {
        let map = ["WNAM": ["p1", "gone"], "WEU": [], "SEAS": ["gone"]]
        #expect(LoadBalancerEditPayload.regionPools(map, validPoolIds: ["p1", "p2"]) == ["WNAM": ["p1"]])
        #expect(LoadBalancerEditPayload.regionPools(map, validPoolIds: nil) == ["WNAM": ["p1", "gone"], "SEAS": ["gone"]])
    }

    @Test("Load balancer decodes affinity attributes and region pools")
    func decode() throws {
        let json = Data(#"""
        {"id":"lb1","session_affinity":"header","session_affinity_ttl":1800,
         "session_affinity_attributes":{"headers":["x-user"],"require_all_headers":true,"zero_downtime_failover":"temporary"},
         "region_pools":{"WNAM":["p1"],"WEU":["p2","p1"]}}
        """#.utf8)
        let lb = try JSONDecoder().decode(LoadBalancer.self, from: json)
        #expect(lb.sessionAffinityAttributes?.headers == ["x-user"])
        #expect(lb.sessionAffinityAttributes?.requireAllHeaders == true)
        #expect(lb.regionPools?["WEU"] == ["p2", "p1"])
        #expect(lb.sessionAffinityTTL == 1800)
    }

    @Test("Every offered region has a name")
    func regionNames() {
        #expect(LBRegion.codes.count == 13)
        #expect(!LBRegion.codes.contains { $0.code == "CHINA" || $0.code == "ALL_REGIONS" })
        #expect(LBRegion.name("UNKNOWN") == "UNKNOWN")
    }
}

@Suite("Custom Error assets")
struct CustomErrorAssetDraftTests {
    @Test("Names allow letters, numbers and underscores only")
    func names() {
        #expect(CustomErrorAssetDraft.isValidName("maintenance_page_2"))
        #expect(!CustomErrorAssetDraft.isValidName("maintenance-page"))
        #expect(!CustomErrorAssetDraft.isValidName("页面"))
        #expect(!CustomErrorAssetDraft.isValidName(""))
    }

    @Test("Source URL must be http(s) with a host")
    func urls() {
        #expect(CustomErrorAssetDraft.isValidURL("https://example.com/errors/500.html"))
        #expect(!CustomErrorAssetDraft.isValidURL("ftp://example.com/a"))
        #expect(!CustomErrorAssetDraft.isValidURL("example.com"))
    }

    @Test("Create sends the name; update sends only description and url")
    func bodies() {
        var draft = CustomErrorAssetDraft()
        draft.name = " page_500 "
        draft.url = " https://example.com/500.html "
        draft.description = "Outage"
        #expect(draft.isValid)
        #expect(draft.createBody()["name"] as? String == "page_500")
        #expect(draft.createBody()["url"] as? String == "https://example.com/500.html")
        #expect(draft.updateBody()["name"] == nil)
        #expect(draft.updateBody()["description"] as? String == "Outage")
    }

    @Test("Asset decodes the documented fields")
    func decode() throws {
        let json = Data(#"{"name":"page_500","description":"Outage","url":"https://example.com/500.html","last_updated":"2026-12-25T00:00:00Z","size_bytes":2048}"#.utf8)
        let asset = try JSONDecoder().decode(CustomErrorAsset.self, from: json)
        #expect(asset.id == "page_500")
        #expect(asset.sizeBytes == 2048)
    }
}

@Suite("R2 lifecycle date conditions and custom domain status")
struct R2DateAndDomainTests {
    @Test("Date conditions are parsed, edited and written back")
    func dateRoundTrip() throws {
        let json: JSONValue = .object([
            "id": .string("cutoff"), "enabled": .bool(true), "conditions": .object(["prefix": .string("tmp/")]),
            "deleteObjectsTransition": .object(["condition": .object(["type": .string("Date"), "date": .string("2027-01-01T00:00:00Z")])]),
            "storageClassTransitions": .array([.object([
                "condition": .object(["type": .string("Date"), "date": .string("2026-12-31T00:00:00.000Z")]),
                "storageClass": .string("InfrequentAccess")
            ])])
        ])
        var rule = R2LifecycleRuleDraft(json: json)
        let delete = try #require(rule.deleteOnDate)
        #expect(R2LifecycleRuleDraft.formatDate(delete, calendar: Self.utc) == "2027-01-01T00:00:00Z")
        #expect(rule.infrequentAccessOnDate != nil)
        #expect(rule.validationError == nil)
        // Unchanged day keeps the original condition verbatim.
        #expect(rule.json["storageClassTransitions"]?.arrayValue?.first?["condition"]?["date"]?.stringValue == "2026-12-31T00:00:00.000Z")

        rule.deleteOnDate = Self.utc.date(from: DateComponents(year: 2027, month: 3, day: 15))
        let out = rule.json
        #expect(out["deleteObjectsTransition"]?["condition"]?["type"]?.stringValue == "Date")
        #expect(out["deleteObjectsTransition"]?["condition"]?["date"]?.stringValue?.hasPrefix("2027-03-1") == true)
    }

    @Test("Switching an action from date to days writes an Age condition")
    func dateToDays() {
        var rule = R2LifecycleRuleDraft(id: "r", deleteOnDate: Date(timeIntervalSince1970: 1_800_000_000))
        rule.deleteOnDate = nil
        rule.deleteAfterDays = 30
        let condition = rule.json["deleteObjectsTransition"]?["condition"]
        #expect(condition?["type"]?.stringValue == "Age")
        #expect(condition?["maxAge"]?.intValue == 30 * 86_400)
    }

    @Test("Date validation: one condition per action, move before delete")
    func dateValidation() {
        let early = Date(timeIntervalSince1970: 1_800_000_000)
        let late = early.addingTimeInterval(30 * 86_400)
        var rule = R2LifecycleRuleDraft(id: "r", deleteAfterDays: 10, deleteOnDate: late)
        #expect(rule.validationError != nil)
        rule = R2LifecycleRuleDraft(id: "r", deleteOnDate: early, infrequentAccessOnDate: late)
        #expect(rule.validationError != nil)
        rule = R2LifecycleRuleDraft(id: "r", deleteOnDate: late, infrequentAccessOnDate: early)
        #expect(rule.validationError == nil)
    }

    @Test("Custom domain status object is combined; missing status is unknown, not active")
    func domainStatus() throws {
        func decode(_ text: String) throws -> R2CustomDomain {
            try JSONDecoder().decode(R2CustomDomain.self, from: Data(text.utf8))
        }
        #expect(try decode(#"{"domain":"a.example.com","status":{"ownership":"active","ssl":"pending"}}"#).status == "pending")
        #expect(try decode(#"{"domain":"a.example.com","status":{"ownership":"active","ssl":"active"}}"#).status == "active")
        #expect(try decode(#"{"domain":"a.example.com","status":{"ownership":"blocked","ssl":"active"}}"#).status == "blocked")
        #expect(try decode(#"{"domain":"a.example.com","status":"active"}"#).status == "active")
        #expect(try decode(#"{"domain":"a.example.com"}"#).status == nil)
        #expect(try decode(#"{"domain":"a.example.com","status":{"ownership":1}}"#).status == nil)
        #expect(try decode(#"{"domain":"a.example.com","zoneName":"example.com","status":{}}"#).zoneName == "example.com")
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
}

// MARK: - Health check preview

private final class PreviewMockService: ZoneMonitoringServiceProtocol, @unchecked Sendable {
    var statuses: [String]
    var createError: Error?
    private(set) var deletedPreviewIds: [String] = []
    private(set) var getCount = 0

    init(statuses: [String], createError: Error? = nil) {
        self.statuses = statuses
        self.createError = createError
    }

    private func check(_ status: String) -> HealthCheck? {
        HealthCheck(json: .object(["id": .string("pv1"), "name": .string("t"), "status": .string(status),
                                   "failure_reason": .string(status == "unhealthy" ? "TCP connection failed" : "")]))
    }

    func createHealthCheckPreview(zoneId: String, body: JSONValue) async throws -> HealthCheck? {
        if let createError { throw createError }
        return check(statuses.removeFirst())
    }

    func getHealthCheckPreview(zoneId: String, id: String) async throws -> HealthCheck? {
        getCount += 1
        return check(statuses.isEmpty ? "unknown" : statuses.removeFirst())
    }

    func deleteHealthCheckPreview(zoneId: String, id: String) async throws { deletedPreviewIds.append(id) }

    struct Unused: Error {}
    func listHealthChecks(zoneId: String) async throws -> [HealthCheck] { [] }
    func createHealthCheck(zoneId: String, body: JSONValue) async throws { throw Unused() }
    func updateHealthCheck(zoneId: String, id: String, body: JSONValue) async throws { throw Unused() }
    func patchHealthCheck(zoneId: String, id: String, body: JSONValue) async throws { throw Unused() }
    func deleteHealthCheck(zoneId: String, id: String) async throws { throw Unused() }
    func getPageShieldSettings(zoneId: String) async throws -> PageShieldSettings { throw Unused() }
    func updatePageShieldSettings(zoneId: String, settings: PageShieldSettings) async throws -> PageShieldSettings { throw Unused() }
    func listPageShieldResources(zoneId: String, kind: PageShieldResourceKind) async throws -> [PageShieldResource] { [] }
    func listPageShieldPolicies(zoneId: String) async throws -> [PageShieldPolicy] { [] }
    func createPageShieldPolicy(zoneId: String, body: JSONValue) async throws { throw Unused() }
    func updatePageShieldPolicy(zoneId: String, id: String, body: JSONValue) async throws { throw Unused() }
    func deletePageShieldPolicy(zoneId: String, id: String) async throws { throw Unused() }
}

@MainActor
@Suite("Health check preview")
struct HealthCheckPreviewTests {
    private var draft: HealthCheckDraft {
        var draft = HealthCheckDraft()
        draft.name = "origin"
        draft.address = "example.com"
        return draft
    }

    @Test("Polls until a final status, then deletes the preview")
    func pollsAndCleansUp() async {
        let mock = PreviewMockService(statuses: ["unknown", "unknown", "unhealthy"])
        let viewModel = HealthChecksViewModel(zoneId: "z", service: mock)
        let result = await viewModel.preview(draft: draft, attempts: 5, interval: .zero)
        #expect(result == .success(.unhealthy(reason: "TCP connection failed")))
        #expect(mock.getCount == 2)
        #expect(mock.deletedPreviewIds == ["pv1"])
    }

    @Test("Stops after the attempt limit with a pending result and still cleans up")
    func pendingAfterLimit() async {
        let mock = PreviewMockService(statuses: ["unknown"])
        let viewModel = HealthChecksViewModel(zoneId: "z", service: mock)
        let result = await viewModel.preview(draft: draft, attempts: 2, interval: .zero)
        #expect(result == .success(.pending))
        #expect(mock.getCount == 2)
        #expect(mock.deletedPreviewIds == ["pv1"])
    }

    @Test("A plan rejection is returned as an error and nothing is left to delete")
    func planRejection() async {
        let error = APIError.cloudflareError("health checks disabled for zone: validation failed (Code 1002)")
        let mock = PreviewMockService(statuses: [], createError: error)
        let viewModel = HealthChecksViewModel(zoneId: "z", service: mock)
        let result = await viewModel.preview(draft: draft, attempts: 2, interval: .zero)
        guard case .failure(let failure) = result else {
            Issue.record("expected failure")
            return
        }
        #expect(PlanErrorTranslator.isPlanRestriction(failure.message))
        #expect(mock.deletedPreviewIds.isEmpty)
    }

    @Test("Outcome mapping")
    func outcomes() {
        #expect(HealthCheckPreviewOutcome(check: nil) == .pending)
        #expect(HealthCheckPreviewOutcome.healthy.isFinal)
        #expect(!HealthCheckPreviewOutcome.pending.isFinal)
    }
}

@Suite("Page Shield content security rules")
struct PageShieldPolicyDraftTests {
    @Test("Draft round-trips a policy and builds the documented body")
    func body() throws {
        let policy = try #require(PageShieldPolicy(json: .object([
            "id": .string("c1"), "description": .string("Checkout"), "action": .string("allow"),
            "enabled": .bool(true), "expression": .string("ends_with(http.request.uri.path, \"/checkout\")"),
            "value": .string("script-src 'none';")
        ])))
        let draft = PageShieldPolicyDraft(policy: policy)
        let body = draft.body
        #expect(body["action"]?.stringValue == "allow")
        #expect(body["enabled"]?.boolValue == true)
        #expect(body["value"]?.stringValue == "script-src 'none';")
        #expect(body["id"] == nil)
        #expect(Set(body.objectValue?.keys.map { $0 } ?? []) == ["action", "description", "enabled", "expression", "value"])
    }

    @Test("Validation and unknown actions")
    func validation() {
        var draft = PageShieldPolicyDraft()
        #expect(draft.validationError != nil)
        draft.expression = "true"
        #expect(draft.validationError != nil)
        draft.value = "script-src 'self';"
        #expect(draft.validationError == nil)
        let odd = PageShieldPolicy(json: .object(["id": .string("c2"), "action": .string("block")]))
        #expect(odd.map(PageShieldPolicyDraft.init(policy:))?.action == "log")
    }

    @Test("The add-on limit error is shown as a plan restriction")
    func planError() {
        let message = "1 validation errors: exceeded the maximum number of rules in the phase http_response_page_shield: 1 out of 0"
        #expect(PlanErrorTranslator.isPlanRestriction(message))
    }
}

// MARK: - Delete errors

@MainActor
@Suite("Actions that cannot start report an error")
struct ActionFailureTests {
    private final class Probe: BaseLoadableViewModel {}

    @Test("reportActionFailure counts as a failed action")
    func countsAsFailure() async {
        let probe = Probe()
        let ok = await probe.succeeded { probe.reportActionFailure(BaseLoadableViewModel.staleItemMessage) }
        #expect(!ok)
        #expect(!BaseLoadableViewModel.staleItemMessage.isEmpty)
        #expect(!BaseLoadableViewModel.missingAccountMessage.isEmpty)
    }
}

// MARK: - Increase Contrast

@Suite("Increase Contrast accent values")
struct HighContrastAccentTests {
    @Test("Every preset reaches 7:1 in both modes when contrast is increased")
    func presetsReachEnhancedRatio() throws {
        for theme in AppThemeColor.allCases {
            guard let pair = theme.presetPalette else { continue }
            let high = ColorContrast.highContrast(pair)
            #expect(ColorContrast.ratio(high.light, ColorContrast.lightGroupedBackground) >= ColorContrast.enhancedTextRatio, "\(theme) light")
            #expect(ColorContrast.ratio(high.dark, ColorContrast.darkCardBackground) >= ColorContrast.enhancedTextRatio, "\(theme) dark")
            // Never lower than the normal value.
            #expect(ColorContrast.ratio(high.light, ColorContrast.lightGroupedBackground) >= ColorContrast.ratio(pair.light, ColorContrast.lightGroupedBackground))
        }
    }

    @Test("Values that already pass are kept")
    func keepsPassingValues() {
        let pair = (light: RGBColor.black, dark: RGBColor.white)
        let high = ColorContrast.highContrast(pair)
        #expect(high.light == .black && high.dark == .white)
    }
}

// MARK: - Origin CA

@Suite("Origin CA certificates")
struct OriginCATests {
    @Test("Hostnames are split, lower-cased and de-duplicated")
    func hostnames() {
        var draft = OriginCACreateDraft()
        draft.hostnamesText = "Example.com, *.example.com\nexample.com  api.example.com"
        #expect(draft.hostnames == ["example.com", "*.example.com", "api.example.com"])
        #expect(draft.isValid)
        draft.hostnamesText = " , "
        #expect(!draft.isValid)
    }

    @Test("Request type follows the key source; pasted CSR must be PEM")
    func requestType() {
        var draft = OriginCACreateDraft()
        draft.hostnamesText = "example.com"
        #expect(draft.requestType == "origin-ecc")
        draft.generateKey = false
        #expect(draft.requestType == "origin-rsa")
        #expect(!draft.isValid)
        draft.pastedCSR = "-----BEGIN CERTIFICATE REQUEST-----\nAAAA\n-----END CERTIFICATE REQUEST-----"
        #expect(draft.isValid)
        let body = draft.body(csr: "CSR", requestType: draft.requestType)
        #expect(body["requested_validity"] as? Int == 5475)
        #expect(body["hostnames"] as? [String] == ["example.com"])
        #expect(OriginCACreateDraft.validityOptions == [7, 30, 90, 365, 730, 1095, 5475])
    }

    @Test("DER lengths use short and long form")
    func derLength() {
        #expect(OriginCSRBuilder.DER.length(5) == Data([0x05]))
        #expect(OriginCSRBuilder.DER.length(0x80) == Data([0x81, 0x80]))
        #expect(OriginCSRBuilder.DER.length(0x1234) == Data([0x82, 0x12, 0x34]))
    }

    @Test("CSR is signed by the generated key and wrapped as PEM")
    func csrSignature() throws {
        let key = P256.Signing.PrivateKey()
        let output = try OriginCSRBuilder.make(commonName: "cloudns-test.example.com", key: key)
        #expect(output.csrPEM.hasPrefix("-----BEGIN CERTIFICATE REQUEST-----\n"))
        #expect(output.csrPEM.hasSuffix("-----END CERTIFICATE REQUEST-----\n"))
        #expect(output.privateKeyPEM.contains("PRIVATE KEY"))
        let body = output.csrPEM.split(separator: "\n").dropFirst().dropLast().joined()
        let der = try #require(Data(base64Encoded: body))
        #expect(der.first == 0x30)
        // The signed CertificationRequestInfo is the first element; its signature must verify.
        let info = OriginCSRBuilder.certificationRequestInfo(commonName: "cloudns-test.example.com",
                                                             publicKeyInfo: key.publicKey.derRepresentation)
        #expect(der.range(of: info) != nil)
        let signature = try OriginCATests.signature(fromCSR: der, infoLength: info.count)
        #expect(key.publicKey.isValidSignature(signature, for: info))
    }

    /// Reads the BIT STRING after CertificationRequestInfo and the AlgorithmIdentifier.
    static func signature(fromCSR der: Data, infoLength: Int) throws -> P256.Signing.ECDSASignature {
        let bytes = [UInt8](der)
        func readLength(_ index: inout Int) -> Int {
            let first = Int(bytes[index]); index += 1
            guard first & 0x80 != 0 else { return first }
            var value = 0
            for _ in 0 ..< (first & 0x7F) { value = (value << 8) | Int(bytes[index]); index += 1 }
            return value
        }
        var index = 1
        _ = readLength(&index) // outer SEQUENCE
        index += infoLength // CertificationRequestInfo
        index += 1
        let algLength = readLength(&index)
        index += algLength // AlgorithmIdentifier
        index += 1 // BIT STRING tag
        let bitLength = readLength(&index)
        let start = index + 1 // skip unused-bits byte
        return try P256.Signing.ECDSASignature(derRepresentation: Data(bytes[start ..< (index + bitLength)]))
    }
}
