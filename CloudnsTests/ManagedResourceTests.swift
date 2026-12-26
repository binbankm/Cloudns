@testable import Cloudns
import Foundation
import SwiftUI
import Testing

// MARK: - Shared resource lists (gap batch)

/// Records requests and answers list calls with fixed items.
actor MockJSONClient: CloudflareJSONClientProtocol {
    struct Call: Equatable {
        let method: String
        let path: String
        let body: JSONValue?
    }

    private(set) var calls: [Call] = []
    var responses: [String: JSONValue] = [:]

    init(responses: [String: JSONValue] = [:]) {
        self.responses = responses
    }

    func send(_ path: String, method: String, query: [URLQueryItem], body: JSONValue?) async throws -> JSONValue? {
        calls.append(Call(method: method, path: path, body: body))
        return responses[path]
    }

    func listAllPages(_ path: String, query: [URLQueryItem], perPage: Int) async throws -> [JSONValue] {
        calls.append(Call(method: "GET", path: path, body: nil))
        return responses[path]?.arrayValue ?? []
    }
}

@Suite("Resource Draft Tests")
struct ResourceDraftTests {
    private let fields = [
        ResourceField(path: "name", title: "Name", kind: .text(technical: false), isRequired: true),
        ResourceField(path: "url", title: "URL", kind: .text(technical: true), isRequired: true, isEditableAfterCreate: false),
        ResourceField(path: "enabled", title: "Enabled", kind: .toggle, defaultValue: .bool(true)),
        ResourceField(path: "settings.batch_size", title: "Batch Size", kind: .number),
        ResourceField(path: "include", title: "Emails", kind: .list),
        ResourceField(path: "secret", title: "Secret", kind: .secret)
    ]

    @Test("A new draft uses defaults and builds nested bodies")
    func newDraftBody() {
        var draft = ResourceDraft(fields: fields, item: nil)
        #expect(draft["enabled"] == .bool(true))
        #expect(draft.missingFields(fields, isNew: true).map(\.path) == ["name", "url"])
        draft["name"] = .text("  Ops  ")
        draft["url"] = .text("https://hooks.example.com/x")
        draft["settings.batch_size"] = .text("10")
        draft["include"] = .text("a@example.com, b@example.com\nc@example.com")
        #expect(draft.missingFields(fields, isNew: true).isEmpty)
        let body = draft.body(fields, isNew: true, fixed: ["type": .string("generic")])
        #expect(body["name"] == .string("Ops"))
        #expect(body["type"] == .string("generic"))
        #expect(body["enabled"] == .bool(true))
        #expect(body["settings"]?["batch_size"] == .number(10))
        #expect(body["include"]?.arrayValue?.count == 3)
        // An empty secret is left out instead of overwriting the stored one.
        #expect(body["secret"] == nil)
    }

    @Test("Editing skips fields that can't change and can send only changes")
    func editBody() {
        let item: JSONValue = .object([
            "id": .string("w1"), "name": .string("Ops"), "url": .string("https://a.example"),
            "enabled": .bool(false), "settings": .object(["batch_size": .number(5)]),
            "include": .array([.string("a@example.com")]), "secret": .string("hidden")
        ])
        var draft = ResourceDraft(fields: fields, item: item)
        #expect(draft["settings.batch_size"] == .text("5"))
        #expect(draft["include"] == .text("a@example.com"))
        #expect(draft["secret"] == .text(""))
        draft["name"] = .text("Ops 2")
        let full = draft.body(fields, isNew: false)
        #expect(full["url"] == nil)
        #expect(full["enabled"] == .bool(false))
        let changes = draft.body(fields, isNew: false, changesOnly: true)
        #expect(changes.objectValue?.keys.sorted() == ["name"])
        // A field that can't change is not required when editing.
        draft["url"] = .text("")
        #expect(draft.missingFields(fields, isNew: false).isEmpty)
    }

    @Test("Multiline values end with a newline; choices and numbers ignore blanks")
    func encoding() {
        #expect(ResourceDraft.encode(.text("-----BEGIN-----\nabc\n-----END-----  "), kind: .multiline)
            == .string("-----BEGIN-----\nabc\n-----END-----\n"))
        #expect(ResourceDraft.encode(.text(""), kind: .choice([])) == nil)
        #expect(ResourceDraft.encode(.text("x"), kind: .number) == nil)
        #expect(ResourceDraft.encode(.text(""), kind: .list) == .array([]))
    }

    @Test("Items without an id get a stable position id")
    func itemIds() {
        let items = ResourceListViewModel.items(
            from: [.object(["id": .string("r1")]), .object(["pattern": .string("x")])], idPath: "id"
        )
        #expect(items.map(\.id) == ["r1", "item-1"])
        let byName = ResourceListViewModel.items(from: [.object(["name": .string("allow-list")])], idPath: "name")
        #expect(byName.first?.id == "allow-list")
    }
}

@Suite("Workers Routes Spec Tests")
struct WorkerRoutesSpecTests {
    @Test("Routes use the zone endpoints and the pattern/script body")
    func endpoints() async throws {
        let client = MockJSONClient(responses: [
            "zones/z1/workers/routes": .array([.object(["id": .string("r1"), "pattern": .string("example.com/*"), "script": .string("edge")])]),
            "accounts/a1/workers/scripts": .array([.object(["id": .string("b-worker")]), .object(["id": .string("a-worker")])])
        ])
        let spec = ZoneResourceSpecs.workerRoutes(zoneId: "z1", accountId: "a1", client: client)
        let items = try await spec.api.list()
        #expect(spec.rowTitle(items[0]) == "example.com/*")
        #expect(spec.rowSubtitle(items[0]) == "edge")

        var draft = ResourceDraft(fields: spec.fields, item: nil)
        draft["pattern"] = .text("example.com/api/*")
        draft["script"] = .text("edge")
        try await spec.api.create?(draft.body(spec.fields, isNew: true))
        try await spec.api.update?("r1", draft.body(spec.fields, isNew: false))
        try await spec.api.delete?("r1")
        let choices = try await spec.loadChoices?()
        #expect(choices?["script"]?.map(\.value) == ["a-worker", "b-worker"])

        let calls = await client.calls
        #expect(calls.map(\.method) == ["GET", "POST", "PUT", "DELETE", "GET"])
        #expect(calls[1].path == "zones/z1/workers/routes")
        #expect(calls[2].path == "zones/z1/workers/routes/r1")
        #expect(calls[1].body?["pattern"] == .string("example.com/api/*"))
        #expect(calls[1].body?["script"] == .string("edge"))
    }

    @Test("Without an account the Worker is typed instead of picked")
    func noAccount() {
        let spec = ZoneResourceSpecs.workerRoutes(zoneId: "z1", accountId: nil, client: MockJSONClient())
        #expect(spec.loadChoices == nil)
        #expect(spec.canCreate && spec.canEdit && spec.canDelete)
    }
}
