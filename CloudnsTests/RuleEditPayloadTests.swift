@testable import Cloudns
import Foundation
import Testing

// MARK: - IP Access / Email Routing / Gateway rule edits

@Suite("Rule Edit Payload Tests")
struct RuleEditPayloadTests {
    @Test("IP Access edit repeats configuration and trims notes")
    func ipAccessPayload() {
        let rule = IPAccessRule(id: "r1", mode: "block", configuration: .init(target: "ip", value: "1.2.3.4"), notes: "old")
        let body = IPAccessRuleEdit.payload(rule: rule, mode: "managed_challenge", notes: "  new note ")
        #expect(body["mode"] as? String == "managed_challenge")
        #expect(body["notes"] as? String == "new note")
        let configuration = body["configuration"] as? [String: String]
        #expect(configuration == ["target": "ip", "value": "1.2.3.4"])
    }

    @Test("Email rule edit keeps priority and name, replaces forward destination")
    func emailForwardPayload() {
        let rule = EmailRoutingRule(
            id: "e1",
            name: "Forward info",
            enabled: true,
            priority: 7,
            matchers: [.init(type: "literal", field: "to", value: "info@example.com")],
            actions: [.init(type: "forward", value: ["old@example.net"])]
        )
        let body = EmailRoutingRuleEdit.payload(rule: rule, matchAddress: "hello@example.com", destination: "new@example.net", enabled: false)
        #expect(body["priority"] as? Int == 7)
        #expect(body["name"] as? String == "Forward info")
        #expect(body["enabled"] as? Bool == false)
        let matchers = body["matchers"] as? [[String: String]]
        #expect(matchers == [["type": "literal", "field": "to", "value": "hello@example.com"]])
        let actions = body["actions"] as? [[String: Any]]
        #expect(actions?.count == 1)
        #expect(actions?.first?["type"] as? String == "forward")
        #expect(actions?.first?["value"] as? [String] == ["new@example.net"])
    }

    @Test("Email rule edit keeps Worker action untouched")
    func emailWorkerPayload() {
        let rule = EmailRoutingRule(
            id: "e2",
            matchers: [.init(type: "literal", field: "to", value: "bot@example.com")],
            actions: [.init(type: "worker", value: ["my-worker"])]
        )
        let body = EmailRoutingRuleEdit.payload(rule: rule, matchAddress: "bot@example.com", destination: nil, enabled: true)
        let actions = body["actions"] as? [[String: Any]]
        #expect(actions?.first?["type"] as? String == "worker")
        #expect(actions?.first?["value"] as? [String] == ["my-worker"])
    }

    @Test("Email full address joins the zone name")
    func emailFullAddress() {
        #expect(EmailRoutingRuleEdit.fullAddress(" Info ", zoneName: "example.com") == "info@example.com")
        #expect(EmailRoutingRuleEdit.fullAddress("a@b.com", zoneName: "example.com") == "a@b.com")
        #expect(EmailRoutingRuleEdit.fullAddress("info", zoneName: "") == "info")
    }

    @Test("Gateway: only name / description / status changes use PATCH")
    func gatewayNeedsReplace() {
        let rule = GatewayRule(id: "g1", name: "Block", action: "block", traffic: "dns.fqdn == \"a.com\"")
        #expect(!GatewayRuleEdit.needsReplace(original: rule, action: "block", traffic: "dns.fqdn == \"a.com\""))
        #expect(GatewayRuleEdit.needsReplace(original: rule, action: "allow", traffic: "dns.fqdn == \"a.com\""))
        #expect(GatewayRuleEdit.needsReplace(original: rule, action: "block", traffic: "dns.fqdn == \"b.com\""))
    }

    @Test("Gateway replace body keeps writable fields and drops read-only ones")
    func gatewayReplaceBody() throws {
        let current = try JSONDecoder().decode([String: JSONValue].self, from: Data("""
        {
          "id": "g1", "version": 3, "created_at": "2026-01-01T00:00:00Z", "read_only": false,
          "name": "Old", "action": "block", "enabled": true, "filters": ["dns"],
          "traffic": "dns.fqdn == \\"a.com\\"", "identity": "", "precedence": 1200,
          "rule_settings": {"block_page_enabled": true},
          "expiration": {"expires_at": "2027-01-01T00:00:00Z", "duration": 60, "expired": false},
          "schedule": null
        }
        """.utf8))

        let same = GatewayRuleEdit.replaceBody(current: current, name: "New", description: "d", enabled: false, action: "block", traffic: "dns.fqdn == \"b.com\"")
        #expect(same["id"] == nil)
        #expect(same["version"] == nil)
        #expect(same["created_at"] == nil)
        #expect(same["read_only"] == nil)
        #expect(same["schedule"] == nil)
        #expect(same["precedence"] as? Int == 1200)
        #expect(same["filters"] as? [String] == ["dns"])
        #expect(same["rule_settings"] != nil)
        #expect(same["name"] as? String == "New")
        #expect(same["traffic"] as? String == "dns.fqdn == \"b.com\"")
        let expiration = try #require(same["expiration"] as? [String: Any])
        #expect(expiration["expired"] == nil)
        #expect(expiration["expires_at"] as? String == "2027-01-01T00:00:00Z")

        let changed = GatewayRuleEdit.replaceBody(current: current, name: "New", description: "", enabled: true, action: "allow", traffic: "dns.fqdn == \"a.com\"")
        #expect(changed["rule_settings"] == nil)
        #expect(changed["action"] as? String == "allow")
    }

    @Test("Gateway patch body has only the documented fields")
    func gatewayPatchBody() {
        let body = GatewayRuleEdit.patchBody(name: "N", description: "", enabled: true)
        #expect(Set(body.keys) == ["name", "description", "enabled"])
    }
}
