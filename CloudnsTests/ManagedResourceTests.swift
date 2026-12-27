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

    @Test("List search matches the row title and subtitle, case-insensitively")
    func searchMatches() {
        let spec = ZoneResourceSpecs.workerRoutes(zoneId: "z1", accountId: nil, client: MockJSONClient())
        let item: JSONValue = .object([
            "id": .string("r1"), "pattern": .string("example.com/api/*"), "script": .string("edge")
        ])
        #expect(spec.matches(item, query: ""))
        #expect(spec.matches(item, query: "  "))
        #expect(spec.matches(item, query: "EXAMPLE.COM"))
        #expect(spec.matches(item, query: "edge"))
        #expect(!spec.matches(item, query: "other-worker"))
    }
}

// MARK: - Clearing fields (explicit null / "" / [] instead of omitting the key)

@Suite("Resource Draft Clearing Tests")
struct ResourceDraftClearingTests {
    private let fields = [
        ResourceField(path: "name", title: "Name", kind: .text(technical: false), isRequired: true),
        ResourceField(path: "comment", title: "Comment", kind: .text(technical: false), clearedValue: .string("")),
        ResourceField(path: "origin", title: "Origin", kind: .text(technical: true), clearedValue: .null),
        ResourceField(path: "exclude", title: "Exclude", kind: .json, clearedValue: .array([])),
        ResourceField(path: "secret", title: "Secret", kind: .secret)
    ]
    private let item: JSONValue = .object([
        "name": .string("Ops"), "comment": .string("hi"), "origin": .string("o.example.com"),
        "exclude": .array([.object(["email": .object(["email": .string("a@example.com")])])])
    ])

    @Test("Clearing a field sends its cleared value on PATCH and full update")
    func clearedFieldsAreSent() {
        var draft = ResourceDraft(fields: fields, item: item)
        draft["comment"] = .text("")
        draft["origin"] = .text("  ")
        draft["exclude"] = .text("")
        let patch = draft.body(fields, isNew: false, changesOnly: true)
        #expect(patch["comment"] == .string(""))
        #expect(patch["origin"] == .null)
        #expect(patch["exclude"] == .array([]))
        #expect(patch["name"] == nil)
        let full = draft.body(fields, isNew: false)
        #expect(full["comment"] == .string("") && full["origin"] == .null && full["exclude"] == .array([]))
        // Empty secret still means "keep the stored one".
        #expect(full["secret"] == nil)
    }

    @Test("Create and untouched-empty fields stay omitted")
    func untouchedEmptyStaysOmitted() {
        var draft = ResourceDraft(fields: fields, item: nil)
        draft["name"] = .text("Ops")
        let created = draft.body(fields, isNew: true)
        #expect(created["comment"] == nil && created["origin"] == nil && created["exclude"] == nil)

        let sparse: JSONValue = .object(["name": .string("Ops")])
        let edit = ResourceDraft(fields: fields, item: sparse)
        let full = edit.body(fields, isNew: false)
        #expect(full["comment"] == nil && full["origin"] == nil && full["exclude"] == nil)
    }

    @Test("Specs declare cleared values for their clearable fields")
    func specClearedValues() {
        func cleared(_ spec: ResourceSpec, _ path: String) -> JSONValue? {
            spec.fields.first { $0.path == path }?.clearedValue
        }
        let tunnel = AccountResourceSpecs.tunnelRoutes(accountId: "a1")
        #expect(cleared(tunnel, "comment") == .string(""))
        #expect(cleared(tunnel, "virtual_network_id") == .null)
        #expect(cleared(AccountResourceSpecs.virtualNetworks(accountId: "a1"), "comment") == .string(""))
        let groups = AccountResourceSpecs.accessGroups(accountId: "a1")
        #expect(cleared(groups, "exclude") == .array([]) && cleared(groups, "require") == .array([]))
        #expect(cleared(AccountResourceSpecs.gatewayLists(accountId: "a1"), "description") == .string(""))
        let logpush = AccountResourceSpecs.logpushJobs(accountId: "a1")
        #expect(cleared(logpush, "name") == .null && cleared(logpush, "output_options") == .null)
        let zoneLogpush = ZoneResourceSpecs.zoneLogpushJobs(zoneId: "z1")
        #expect(cleared(zoneLogpush, "name") == .null && cleared(zoneLogpush, "output_options") == .null)
        let hostnames = ZoneResourceSpecs.customHostnames(zoneId: "z1")
        #expect(cleared(hostnames, "custom_origin_server") == .null)
        #expect(cleared(hostnames, "custom_origin_sni") == .null)
        // "" is Cloudflare's documented "default CA" value.
        #expect(cleared(hostnames, "ssl.certificate_authority") == .string(""))
        #expect(cleared(ZoneResourceSpecs.workerRoutes(zoneId: "z1", accountId: nil), "script") == .null)
    }

    @Test("Clearing a custom hostname origin and CA reaches the PATCH body")
    func customHostnameClearing() {
        let spec = ZoneResourceSpecs.customHostnames(zoneId: "z1")
        let existing: JSONValue = .object([
            "id": .string("ch1"), "hostname": .string("app.customer.com"),
            "custom_origin_server": .string("origin.example.com"),
            "ssl": .object(["method": .string("http"), "certificate_authority": .string("digicert")])
        ])
        var draft = ResourceDraft(fields: spec.fields, item: existing)
        draft["custom_origin_server"] = .text("")
        draft["ssl.certificate_authority"] = .text("")
        let patch = draft.body(spec.fields, isNew: false, fixed: spec.fixedBody, changesOnly: true)
        #expect(patch["custom_origin_server"] == .null)
        #expect(patch["ssl"]?["certificate_authority"] == .string(""))
    }
}

// MARK: - Variable ↔ secret conversion (single bindings PATCH, no delete-first)

/// In-memory Worker service: records calls and applies binding patches like
/// the settings endpoint (whole list replaces, secret values never read back).
final class StubWorkerService: WorkerServiceProtocol, @unchecked Sendable {
    var bindings: [WorkerBinding]
    var patchError: Error?
    private(set) var calls: [String] = []
    private(set) var lastPatchedBindings: [WorkerBinding] = []

    init(bindings: [WorkerBinding]) { self.bindings = bindings }

    func getWorkerBindings(accountId: String, scriptName: String) async throws -> [WorkerBinding] { bindings }
    func getWorkerSecrets(accountId: String, scriptName: String) async throws -> [WorkerSecret] {
        bindings.filter { $0.type == "secret_text" }.map { WorkerSecret(name: $0.name, type: "secret_text") }
    }

    func patchWorkerBindings(accountId: String, scriptName: String, bindings: [WorkerBinding]) async throws {
        calls.append("patchBindings")
        if let patchError { throw patchError }
        lastPatchedBindings = bindings
        self.bindings = bindings.map {
            $0.type == "secret_text"
                ? WorkerBinding(name: $0.name, type: "secret_text", text: nil)
                : $0
        }
    }

    func putWorkerSecret(accountId: String, scriptName: String, name: String, text: String) async throws {
        calls.append("putSecret")
    }

    func deleteWorkerSecret(accountId: String, scriptName: String, name: String) async throws {
        calls.append("deleteSecret")
    }

    // Unused by these tests.
    func getWorkers(accountId: String) async throws -> [WorkerScript] { [] }
    func listWorkers(accountId: String) async throws -> [WorkerScript] { [] }
    func deleteWorker(accountId: String, scriptName: String) async throws {}
    func getWorkerContent(accountId: String, scriptName: String) async throws -> WorkerScriptContentResult {
        throw APIError.invalidResponse
    }

    func uploadWorkerScript(accountId: String, scriptName: String, code: String, isModule: Bool) async throws {}
    func updateWorkerScriptContent(accountId: String, scriptName: String, content: WorkerScriptContentResult, editedModules: [String: String]) async throws {}
    func getWorkerSubdomain(accountId: String, scriptName: String) async throws -> WorkerSubdomain? { nil }
    func getWorkersAccountSubdomain(accountId: String) async throws -> String? { nil }
    func setWorkerSubdomain(accountId: String, scriptName: String, enabled: Bool) async throws {}
    func getWorkerSchedules(accountId: String, scriptName: String) async throws -> [WorkerSchedule] { [] }
    func putWorkerSchedules(accountId: String, scriptName: String, crons: [String]) async throws {}
    func getWorkerCustomDomains(accountId: String, scriptName: String) async throws -> [WorkerCustomDomain] { [] }
    func attachWorkerDomain(accountId: String, scriptName: String, hostname: String, zoneId: String) async throws {}
    func detachWorkerDomain(accountId: String, domainId: String) async throws {}
    func createWorkerTailSession(accountId: String, scriptName: String) async throws -> WorkerTailSession {
        throw APIError.invalidResponse
    }

    func deleteWorkerTailSession(accountId: String, scriptName: String, tailId: String) async throws {}
    func testWorkerDispatch(urlString: String, httpMethod: String, headers: [String: String], body: String?) async throws -> HTTPInspectionResult {
        throw APIError.invalidResponse
    }

    func getWorkerDeployments(accountId: String, scriptName: String) async throws -> [WorkerDeployment] { [] }
    func rollbackWorkerDeployment(accountId: String, scriptName: String, versionId: String) async throws {}
}

@Suite("Variable Secret Conversion Tests")
@MainActor
struct VariableSecretConversionTests {
    private func makeViewModel(_ service: StubWorkerService) async -> WorkerSecretsViewModel {
        let viewModel = WorkerSecretsViewModel(accountId: "a1", scriptName: "edge", workerService: service)
        await viewModel.fetchSecrets()
        return viewModel
    }

    @Test("Secret to variable is one bindings PATCH and never deletes the secret first")
    func secretToVariable() async throws {
        let service = StubWorkerService(bindings: [
            WorkerBinding(name: "API_KEY", type: "secret_text", text: nil),
            WorkerBinding(name: "ENV", type: "plain_text", text: "prod")
        ])
        let viewModel = await makeViewModel(service)
        try await viewModel.saveVariableOrSecret(name: "API_KEY", value: "now-plain", isSecret: false, wasSecret: true)
        #expect(service.calls == ["patchBindings"])
        let patched = service.lastPatchedBindings.first { $0.name == "API_KEY" }
        #expect(patched?.type == "plain_text" && patched?.text == "now-plain")
        #expect(viewModel.secrets.isEmpty)
        #expect(viewModel.plainVariables.contains { $0.name == "API_KEY" && $0.text == "now-plain" })
    }

    @Test("Variable to secret sends secret_text with the value in the same PATCH")
    func variableToSecret() async throws {
        let service = StubWorkerService(bindings: [
            WorkerBinding(name: "API_KEY", type: "plain_text", text: "old")
        ])
        let viewModel = await makeViewModel(service)
        try await viewModel.saveVariableOrSecret(name: "API_KEY", value: "new-secret", isSecret: true, wasSecret: false)
        #expect(service.calls == ["patchBindings"])
        let patched = service.lastPatchedBindings.first { $0.name == "API_KEY" }
        #expect(patched?.type == "secret_text" && patched?.text == "new-secret")
        #expect(viewModel.secrets.map(\.name) == ["API_KEY"])
        // The secret value is not kept in local binding state.
        #expect(viewModel.allBindings.first { $0.name == "API_KEY" }?.text == nil)
    }

    @Test("A failed conversion keeps the original secret and says so")
    func failedConversionKeepsOriginal() async {
        let service = StubWorkerService(bindings: [
            WorkerBinding(name: "API_KEY", type: "secret_text", text: nil)
        ])
        service.patchError = APIError.cloudflareError("boom")
        let viewModel = await makeViewModel(service)
        do {
            try await viewModel.saveVariableOrSecret(name: "API_KEY", value: "now-plain", isSecret: false, wasSecret: true)
            Issue.record("conversion should have thrown")
        } catch {
            #expect(error.localizedDescription.contains("original entry was kept"))
        }
        #expect(service.calls == ["patchBindings"]) // no deleteSecret
        #expect(viewModel.secrets.map(\.name) == ["API_KEY"])
        #expect(service.bindings.first?.type == "secret_text")
    }
}
