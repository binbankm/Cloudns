@testable import Cloudns
import Foundation
import Testing

// MARK: - Managed ruleset overrides

@Suite("Managed Ruleset Override Tests")
struct ManagedRulesetOverrideTests {
    private let executeJSON = """
    {
      "id": "exec1",
      "version": "2",
      "action": "execute",
      "expression": "true",
      "description": "Cloudflare Managed",
      "enabled": true,
      "last_updated": "2026-12-01T00:00:00Z",
      "action_parameters": {
        "id": "efb7b8c949ac4650a09736fc376e9aee",
        "overrides": {
          "action": "log",
          "categories": [{ "category": "wordpress", "enabled": true }],
          "rules": [{ "id": "r9", "action": "block" }]
        }
      }
    }
    """

    private func rule(_ json: String) throws -> WAFRule {
        try JSONDecoder().decode(WAFRule.self, from: Data(json.utf8))
    }

    @Test("Reads the deployed ruleset and its overrides")
    func readsDeployment() throws {
        let deployment = ManagedRulesetOverrides.deployment(of: try rule(executeJSON))
        #expect(deployment.rulesetId == "efb7b8c949ac4650a09736fc376e9aee")
        #expect(deployment.overrideAction == "log")
        #expect(deployment.overrideEnabled == nil)
        #expect(deployment.tagOverrideCount == 1)
        #expect(deployment.ruleOverrideCount == 1)
    }

    @Test("Changing ruleset overrides keeps tag and rule overrides and the ruleset ID")
    func keepsOtherOverrides() throws {
        let body = try ManagedRulesetOverrides.payload(original: try rule(executeJSON), action: "block", rulesetEnabled: true)
        let parameters = try #require(body["action_parameters"] as? [String: Any])
        let overrides = try #require(parameters["overrides"] as? [String: Any])
        #expect(parameters["id"] as? String == "efb7b8c949ac4650a09736fc376e9aee")
        #expect(overrides["action"] as? String == "block")
        #expect(overrides["enabled"] as? Bool == true)
        #expect((overrides["categories"] as? [Any])?.count == 1)
        #expect((overrides["rules"] as? [Any])?.count == 1)
        #expect(body["action"] as? String == "execute")
        #expect(body["id"] == nil)
        #expect(body["version"] == nil)
    }

    @Test("Default removes only the ruleset-level override")
    func defaultRemovesOverride() throws {
        let body = try ManagedRulesetOverrides.payload(original: try rule(executeJSON), action: nil, rulesetEnabled: nil)
        let parameters = try #require(body["action_parameters"] as? [String: Any])
        let overrides = try #require(parameters["overrides"] as? [String: Any])
        #expect(overrides["action"] == nil)
        #expect(overrides["enabled"] == nil)
        #expect(overrides["categories"] != nil)
    }

    @Test("Empty overrides object is dropped")
    func dropsEmptyOverrides() throws {
        let plain = """
        {"id":"e2","action":"execute","expression":"true","enabled":false,
         "action_parameters":{"id":"4814384a9e5d4991b9815dcfc25d2f1f","overrides":{"enabled":false}}}
        """
        let body = try ManagedRulesetOverrides.payload(original: try rule(plain), action: nil, rulesetEnabled: nil)
        let parameters = try #require(body["action_parameters"] as? [String: Any])
        #expect(parameters["overrides"] == nil)
        #expect(parameters["id"] as? String == "4814384a9e5d4991b9815dcfc25d2f1f")
        #expect(body["enabled"] as? Bool == false)
    }

    @Test("Ruleset names come from the zone ruleset list, first name wins")
    func names() {
        let summaries = [
            RulesetSummary(id: "a", name: "Cloudflare Managed Ruleset", description: nil, kind: "managed", phase: "http_request_firewall_managed"),
            RulesetSummary(id: "a", name: "Duplicate", description: nil, kind: "managed", phase: nil),
            RulesetSummary(id: "b", name: nil, description: nil, kind: "zone", phase: nil)
        ]
        let names = ManagedWAFViewModel.names(from: summaries)
        #expect(names == ["a": "Cloudflare Managed Ruleset"])
    }

    @Test("Managed ruleset availability follows the official plan table")
    func catalog() {
        #expect(CloudflareFeatureCatalog.status(.wafFreeManagedRuleset, tier: .free) == .available)
        #expect(CloudflareFeatureCatalog.status(.wafManagedRuleset, tier: .free) == .requiresUpgrade(.pro))
        #expect(CloudflareFeatureCatalog.status(.wafManagedRuleset, tier: .pro) == .available)
    }
}
