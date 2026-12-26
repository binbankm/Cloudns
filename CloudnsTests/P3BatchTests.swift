@testable import Cloudns
import Foundation
import SwiftUI
import Testing

// MARK: - P3 batch: JSON fields, Gateway lists, Custom Hostnames, account specs

@Suite("P3 JSON Field Tests")
struct P3JSONFieldTests {
    @Test("JSON field reads pretty-printed and encodes back to a JSON value")
    func jsonRoundTrip() {
        let field = ResourceField(path: "include", title: "Include Rules (JSON)", kind: .json, isRequired: true)
        let item: JSONValue = .object(["include": .array([.object(["email": .object(["email": .string("a@example.com")])])])])
        let value = ResourceDraft.read(field, from: item)
        #expect(value.text.contains("\"email\""))
        #expect(ResourceDraft.encode(value, kind: .json) == item["include"])
    }

    @Test("Invalid or empty JSON is left out of the body")
    func jsonInvalidOmitted() {
        #expect(ResourceDraft.encode(.text("not json"), kind: .json) == nil)
        #expect(ResourceDraft.encode(.text("  "), kind: .json) == nil)
        #expect(ResourceDraft.encode(.text("{\"a\":1}"), kind: .json) == .object(["a": .number(1)]))
    }
}

@Suite("P3 Gateway List Tests")
struct P3GatewayListTests {
    @Test("Items become value objects; empty items drop the key on update only")
    func gatewayListBody() {
        let body: JSONValue = .object(["name": .string("Blocked"), "items": .array([.string("a.com"), .string("b.com")])])
        let created = AccountResourceSpecs.gatewayListBody(body, droppingEmptyItems: false)
        #expect(created["items"]?.arrayValue?.first?["value"] == .string("a.com"))
        let empty: JSONValue = .object(["name": .string("Blocked"), "items": .array([])])
        #expect(AccountResourceSpecs.gatewayListBody(empty, droppingEmptyItems: true)["items"] == nil)
        #expect(AccountResourceSpecs.gatewayListBody(empty, droppingEmptyItems: false)["items"] == .array([]))
    }
}

@Suite("P3 Custom Hostname Tests")
struct P3CustomHostnameTests {
    @Test("Create body merges fixed ssl.type with dotted ssl fields; hostname fixed after create")
    func customHostnameBody() {
        let spec = ZoneResourceSpecs.customHostnames(zoneId: "z1")
        var draft = ResourceDraft(fields: spec.fields, item: nil)
        draft["hostname"] = .text("app.customer.com")
        draft["ssl.method"] = .text("txt")
        let body = draft.body(spec.fields, isNew: true, fixed: spec.fixedBody)
        #expect(body["hostname"] == .string("app.customer.com"))
        #expect(body["ssl"]?["type"] == .string("dv"))
        #expect(body["ssl"]?["method"] == .string("txt"))
        let existing: JSONValue = .object(["id": .string("ch1"), "hostname": .string("app.customer.com")])
        let edit = ResourceDraft(fields: spec.fields, item: existing)
        let patch = edit.body(spec.fields, isNew: false, fixed: spec.fixedBody, changesOnly: true)
        #expect(patch["hostname"] == nil)
    }
}

@Suite("P3 Account Spec Tests")
struct P3AccountSpecTests {
    @Test("Account specs expose the expected actions; virtual networks cannot be created")
    func accountSpecs() {
        #expect(AccountResourceSpecs.logpushJobs(accountId: "a1").canCreate)
        #expect(AccountResourceSpecs.accessGroups(accountId: "a1").canEdit)
        #expect(AccountResourceSpecs.identityProviders(accountId: "a1").canDelete)
        #expect(AccountResourceSpecs.gatewayLists(accountId: "a1").canCreate)
        #expect(AccountResourceSpecs.tunnelRoutes(accountId: "a1").canCreate)
        let virtualNetworks = AccountResourceSpecs.virtualNetworks(accountId: "a1")
        #expect(!virtualNetworks.canCreate && virtualNetworks.canEdit && virtualNetworks.canDelete)
        #expect(!AIGatewayLogSpecs.logs(accountId: "a1", gatewayId: "g1").canDelete)
    }

    @Test("Access group draft defaults to the everyone rule and encodes JSON rules")
    func accessGroupDraft() {
        let spec = AccountResourceSpecs.accessGroups(accountId: "a1")
        let draft = ResourceDraft(fields: spec.fields, item: nil)
        let body = draft.body(spec.fields, isNew: true)
        #expect(body["include"] == .array([.object(["everyone": .object([:])])]))
    }
}
