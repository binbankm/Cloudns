@testable import Cloudns
import Foundation
import Testing

// MARK: - Rule editing payloads

@Suite("Rule Editing Payload Tests")
struct RuleEditingPayloadTests {
    private func decodeRule(_ json: String) throws -> WAFRule {
        try JSONDecoder().decode(WAFRule.self, from: Data(json.utf8))
    }

    private let cacheRuleJSON = """
    {
      "id": "r1",
      "version": "3",
      "last_updated": "2026-12-01T00:00:00Z",
      "ref": "ref-1",
      "action": "set_cache_settings",
      "expression": "(http.host eq \\"a.example\\")",
      "description": "Cache A",
      "enabled": true,
      "logging": {"enabled": false},
      "action_parameters": {
        "cache": true,
        "edge_ttl": {"mode": "override_origin", "default": 3600, "status_code_ttl": [{"status_code": 404, "value": 60}]},
        "cache_key": {"ignore_query_strings_order": true}
      }
    }
    """

    @Test("Toggle keeps unknown fields and drops read-only ones")
    func testTogglePreservesFields() throws {
        let rule = try decodeRule(cacheRuleJSON)
        let body = try RulePayloadBuilder.payload(original: rule, edit: .toggling(rule, to: false))
        #expect(body["enabled"] as? Bool == false)
        #expect(body["id"] == nil)
        #expect(body["version"] == nil)
        #expect(body["last_updated"] == nil)
        #expect(body["ref"] as? String == "ref-1")
        #expect((body["logging"] as? [String: Any])?["enabled"] as? Bool == false)
        let params = try #require(body["action_parameters"] as? [String: Any])
        #expect((params["cache_key"] as? [String: Any])?["ignore_query_strings_order"] as? Bool == true)
        let edge = try #require(params["edge_ttl"] as? [String: Any])
        #expect(edge["default"] as? Int == 3600)
        #expect(edge["status_code_ttl"] != nil)
    }

    @Test("Form-managed keys are replaced, nested extras kept, other keys kept")
    func testManagedKeysMerge() throws {
        let rule = try decodeRule(cacheRuleJSON)
        var params = ActionParameters()
        params.cache = true
        params.edge_ttl = CacheEdgeTTL(mode: "respect_origin", default_ttl: nil)
        let edit = RuleEdit(
            action: rule.action, expression: "true", description: "Renamed", enabled: true,
            ratelimit: nil, actionParameters: params, managedActionParameterKeys: ["cache", "edge_ttl", "browser_ttl"]
        )
        let body = try RulePayloadBuilder.payload(original: rule, edit: edit)
        #expect(body["expression"] as? String == "true")
        #expect(body["description"] as? String == "Renamed")
        let merged = try #require(body["action_parameters"] as? [String: Any])
        #expect(merged["cache_key"] != nil)
        let edge = try #require(merged["edge_ttl"] as? [String: Any])
        #expect(edge["mode"] as? String == "respect_origin")
        #expect(edge["default"] == nil)
        #expect(edge["status_code_ttl"] != nil)
    }

    @Test("Bypass removes managed TTL objects")
    func testManagedKeyRemoval() throws {
        let rule = try decodeRule(cacheRuleJSON)
        var params = ActionParameters()
        params.cache = false
        let edit = RuleEdit(
            action: rule.action, expression: rule.expression, description: rule.description, enabled: true,
            ratelimit: nil, actionParameters: params, managedActionParameterKeys: ["cache", "edge_ttl", "browser_ttl"]
        )
        let merged = try #require(try RulePayloadBuilder.payload(original: rule, edit: edit)["action_parameters"] as? [String: Any])
        #expect(merged["cache"] as? Bool == false)
        #expect(merged["edge_ttl"] == nil)
        #expect(merged["cache_key"] != nil)
    }

    @Test("Changing the action replaces action_parameters")
    func testActionChange() throws {
        let rule = try decodeRule("""
        {"id": "w1", "action": "skip", "expression": "true", "enabled": true,
         "action_parameters": {"ruleset": "current", "products": ["bic"]}}
        """)
        let edit = RuleEdit(
            action: "block", expression: "true", description: "  ", enabled: true,
            ratelimit: nil, actionParameters: nil, managedActionParameterKeys: []
        )
        let body = try RulePayloadBuilder.payload(original: rule, edit: edit)
        #expect(body["action"] as? String == "block")
        #expect(body["action_parameters"] == nil)
        #expect(body["description"] == nil)
    }

    @Test("Rate limit edit keeps counting_expression")
    func testRatelimitMerge() throws {
        let rule = try decodeRule("""
        {"id": "rl", "action": "block", "expression": "true", "enabled": true,
         "ratelimit": {"characteristics": ["ip.src", "cf.colo.id"], "period": 10, "requests_per_period": 50,
                       "mitigation_timeout": 10, "counting_expression": "http.response.code eq 401"}}
        """)
        let limit = RateLimitConfig(characteristics: ["ip.src", "cf.colo.id"], mitigation_timeout: 0, period: 60, requests_per_period: 5)
        let edit = RuleEdit(
            action: "managed_challenge", expression: "true", description: "Login", enabled: true,
            ratelimit: limit, actionParameters: nil, managedActionParameterKeys: []
        )
        let ratelimit = try #require(try RulePayloadBuilder.payload(original: rule, edit: edit)["ratelimit"] as? [String: Any])
        #expect(ratelimit["period"] as? Int == 60)
        #expect(ratelimit["requests_per_period"] as? Int == 5)
        #expect(ratelimit["mitigation_timeout"] as? Int == 0)
        #expect(ratelimit["counting_expression"] as? String == "http.response.code eq 401")
    }

    @Test("Whole numbers serialize as integers")
    func testIntegerEncoding() throws {
        let rule = try decodeRule(cacheRuleJSON)
        let body = try RulePayloadBuilder.payload(original: rule, edit: .toggling(rule, to: true))
        let data = try JSONSerialization.data(withJSONObject: body)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("3600"))
        #expect(!text.contains("3600.0"))
    }

    @Test("Raw survives the SWR cache round trip")
    func testRawCacheRoundTrip() throws {
        let rule = try decodeRule(cacheRuleJSON)
        let cached = try JSONDecoder().decode(WAFRule.self, from: JSONEncoder().encode(rule))
        #expect(cached == rule)
        #expect(cached.raw == rule.raw)
        let toggled = rule.with(enabled: false)
        if case .object(let object) = toggled.raw {
            #expect(object["enabled"] == .bool(false))
        } else {
            Issue.record("raw should be an object")
        }
    }

    @Test("Rules without raw fall back to typed fields")
    func testTypedFallback() throws {
        let rule = WAFRule(id: "x", action: "block", expression: "true", description: nil, enabled: true)
        let body = try RulePayloadBuilder.payload(original: rule, edit: .toggling(rule, to: false))
        #expect(body["action"] as? String == "block")
        #expect(body["enabled"] as? Bool == false)
    }

    @Test("Rate limit duration follows plan and action")
    func testRateLimitDuration() {
        #expect(RateLimitRules.usesDuration(action: "block", tier: .free))
        #expect(!RateLimitRules.usesDuration(action: "managed_challenge", tier: .business))
        #expect(!RateLimitRules.usesDuration(action: "js_challenge", tier: .unknown))
        #expect(RateLimitRules.usesDuration(action: "challenge", tier: .enterprise))
    }
}

// MARK: - Rule ordering

@Suite("Rule Ordering Tests")
struct RuleOrderingTests {
    private let ids = ["a", "b", "c", "d"]

    @Test("applyingMove matches onMove semantics")
    func testApplyingMove() {
        #expect(RuleOrdering.applyingMove(ids, from: IndexSet(integer: 0), to: 3) == ["b", "c", "a", "d"])
        #expect(RuleOrdering.applyingMove(ids, from: IndexSet(integer: 3), to: 0) == ["d", "a", "b", "c"])
        #expect(RuleOrdering.applyingMove(ids, from: IndexSet(integer: 1), to: 4) == ["a", "c", "d", "b"])
        #expect(RuleOrdering.applyingMove(ids, from: IndexSet(integer: 2), to: 2) == ids)
    }

    @Test("Position uses the new successor, or last")
    func testPosition() {
        #expect(RuleOrdering.position(for: "a", in: ["b", "a", "c"]) == .before("c"))
        #expect(RuleOrdering.position(for: "a", in: ["b", "c", "a"]) == .after(""))
        #expect(RuleOrdering.position(for: "a", in: ["a", "b"]) == .before("b"))
        #expect(RuleOrdering.position(for: "a", in: ["a"]) == nil)
        #expect(RuleOrdering.position(for: "z", in: ids) == nil)
    }

    @Test("Move up/down stays in range")
    func testMoving() {
        #expect(RuleOrdering.moving("b", by: -1, in: ids) == ["b", "a", "c", "d"])
        #expect(RuleOrdering.moving("c", by: 1, in: ids) == ["a", "b", "d", "c"])
        #expect(RuleOrdering.moving("a", by: -1, in: ids) == nil)
        #expect(RuleOrdering.moving("d", by: 1, in: ids) == nil)
        #expect(RuleOrdering.moving("b", by: 0, in: ids) == nil)
    }

    @Test("Position JSON matches the documented shape")
    func testPositionJSON() {
        #expect(RulePosition.before("r2").jsonObject["before"] as? String == "r2")
        #expect(RulePosition.after("").jsonObject["after"] as? String == "")
        #expect(RulePosition.index(1).jsonObject["index"] as? Int == 1)
    }
}

// MARK: - Form helpers

@Suite("Rule Form Helper Tests")
struct RuleFormHelperTests {
    @Test("Redirect form builds static and dynamic targets")
    func testRedirectParameters() {
        let staticParams = RedirectRuleForm.parameters(target: " https://a.example/x ", isDynamic: false, statusCode: 308, preserveQueryString: true)
        #expect(staticParams.from_value?.target_url?.value == "https://a.example/x")
        #expect(staticParams.from_value?.target_url?.expression == nil)
        #expect(staticParams.from_value?.status_code == 308)
        let dynamicParams = RedirectRuleForm.parameters(target: "concat(\"https://b.example\", http.request.uri.path)", isDynamic: true, statusCode: 301, preserveQueryString: false)
        #expect(dynamicParams.from_value?.target_url?.value == nil)
        #expect(dynamicParams.from_value?.target_url?.expression != nil)
    }

    @Test("Transform form only edits static single-target actions")
    func testTransformEditability() {
        var rewrite = ActionParameters()
        rewrite.uri = URIRewrite(path: RewriteTarget(value: "/new", expression: nil), query: nil)
        let staticRule = WAFRule(id: "t1", action: "rewrite", expression: "true", description: nil, action_parameters: rewrite)
        #expect(TransformRuleForm.canEditAction(of: staticRule, phase: RulesetPhase.urlRewrite))

        var dynamic = ActionParameters()
        dynamic.uri = URIRewrite(path: RewriteTarget(value: nil, expression: "lower(http.request.uri.path)"), query: nil)
        let dynamicRule = WAFRule(id: "t2", action: "rewrite", expression: "true", description: nil, action_parameters: dynamic)
        #expect(!TransformRuleForm.canEditAction(of: dynamicRule, phase: RulesetPhase.urlRewrite))

        var headers = ActionParameters()
        headers.headers = [
            "X-A": HeaderTransform(operation: "set", value: "1", expression: nil),
            "X-B": HeaderTransform(operation: "remove", value: nil, expression: nil)
        ]
        let multiHeader = WAFRule(id: "t3", action: "rewrite", expression: "true", description: nil, action_parameters: headers)
        #expect(!TransformRuleForm.canEditAction(of: multiHeader, phase: RulesetPhase.responseHeaders))
    }

    @Test("Header form drops value for remove")
    func testHeaderParameters() {
        let params = TransformRuleForm.headerParameters(name: "X-A", operation: "remove", value: "ignored")
        #expect(params.headers?["X-A"]?.value == nil)
        #expect(TransformRuleForm.headerParameters(name: "X-A", operation: "add", value: "1").headers?["X-A"]?.value == "1")
    }
}
