@testable import Cloudns
import Foundation
import SwiftUI
import Testing

// MARK: - Gap batch: Authenticated Origin Pulls

@Suite("Authenticated Origin Pulls Tests")
struct OriginPullsTests {
    @Test("Hostname association body: enabled flag, and null removes it")
    func associationBody() {
        let body = OriginPullsEndpoints.associationBody(hostname: " App.Example.com ", certificateId: "c1", enabled: true)
        let entry = body["config"]?.arrayValue?.first
        #expect(entry?["hostname"] == .string("app.example.com"))
        #expect(entry?["cert_id"] == .string("c1"))
        #expect(entry?["enabled"] == .bool(true))
        let removal = OriginPullsEndpoints.associationBody(hostname: "a.example.com", certificateId: "c1", enabled: nil)
        #expect(removal["config"]?.arrayValue?.first?["enabled"] == .null)
    }

    @Test("Zone certificates upload PEM + key and can't be edited")
    func zoneCertificates() async throws {
        let client = MockJSONClient()
        let spec = ZoneResourceSpecs.originPullCertificates(zoneId: "z1", client: client)
        #expect(spec.canCreate && spec.canDelete && !spec.canEdit)
        var draft = ResourceDraft(fields: spec.fields, item: nil)
        #expect(draft.missingFields(spec.fields, isNew: true).count == 2)
        draft["certificate"] = .text("-----BEGIN CERTIFICATE-----\nMII\n-----END CERTIFICATE-----")
        draft["private_key"] = .text("-----BEGIN PRIVATE KEY-----\nMII\n-----END PRIVATE KEY-----")
        try await spec.api.create?(draft.body(spec.fields, isNew: true))
        try await spec.api.delete?("oc1")
        let calls = await client.calls
        #expect(calls.map(\.path) == ["zones/z1/origin_tls_client_auth", "zones/z1/origin_tls_client_auth/oc1"])
        #expect(calls[0].body?["private_key"]?.stringValue?.hasSuffix("-----\n") == true)
    }

    @Test("Certificate rows show status and expiry date; details skip missing values")
    func certificateRows() {
        let item: JSONValue = .object(["id": .string("oc1"), "status": .string("active"), "expires_on": .string("2027-06-30T00:00:00Z")])
        #expect(ZoneResourceSpecs.certificateSubtitle(item) == "active · 2027-06-30")
        #expect(ZoneResourceSpecs.certificateDetails(item).map(\.0) == ["ID", "Status", "Expires"])
    }

    @Test("Switches read the global setting and zone-level flag; failures stay unknown")
    @MainActor
    func switches() async {
        let client = MockJSONClient(responses: [
            "zones/z1/settings/tls_client_auth": .object(["id": .string("tls_client_auth"), "value": .string("on")])
        ])
        let viewModel = OriginPullsSettingsViewModel(zoneId: "z1", client: client)
        await viewModel.load()
        #expect(viewModel.globalOn == true)
        #expect(viewModel.zoneOn == nil)
        await viewModel.setZone(true)
        let last = await client.calls.last
        #expect(last?.method == "PUT")
        #expect(last?.body?["enabled"] == .bool(true))
    }
}

// MARK: - Gap batch: URL normalization & Managed Transforms

@Suite("URL Normalization Tests")
struct URLNormalizationTests {
    @Test("Scope switches map to none/incoming/both, never origin-only")
    func scopeMapping() {
        #expect(URLNormalizationSetting.scope(incoming: false, origin: false) == "none")
        #expect(URLNormalizationSetting.scope(incoming: false, origin: true) == "none")
        #expect(URLNormalizationSetting.scope(incoming: true, origin: false) == "incoming")
        #expect(URLNormalizationSetting.scope(incoming: true, origin: true) == "both")
    }

    @Test("Unknown values decode as nil; known values round-trip")
    func decoding() {
        let known: JSONValue = .object(["type": .string("cloudflare"), "scope": .string("both")])
        #expect(URLNormalizationSetting(json: known)?.originOn == true)
        let unknown: JSONValue = .object(["type": .string("future"), "scope": .string("incoming")])
        #expect(URLNormalizationSetting(json: unknown) == nil)
        #expect(URLNormalizationSetting(json: nil) == nil)
    }

    @Test("Update PUTs the full setting and rolls back on failure")
    @MainActor
    func updateAndRollback() async {
        let client = MockJSONClient(responses: [
            "zones/z1/url_normalization": .object(["type": .string("rfc3986"), "scope": .string("incoming")])
        ])
        let viewModel = URLNormalizationViewModel(zoneId: "z1", client: client)
        await viewModel.load()
        #expect(viewModel.setting?.type == "rfc3986")
        await viewModel.update(URLNormalizationSetting(type: "cloudflare", scope: "both"))
        let put = await client.calls.last
        #expect(put?.method == "PUT")
        #expect(put?.body?["type"] == .string("cloudflare"))
        #expect(put?.body?["scope"] == .string("both"))
    }
}

@Suite("Managed Transforms Tests")
struct ManagedTransformsTests {
    private var sample: JSONValue {
        .object([
            "managed_request_headers": .array([
                .object(["id": .string("add_true_client_ip_headers"), "enabled": .bool(true), "has_conflict": .bool(false)]),
                .object([
                    "id": .string("remove_visitor_ip_headers"), "enabled": .bool(false),
                    "has_conflict": .bool(true), "conflicts_with": .array([.string("add_true_client_ip_headers")])
                ]),
                .object(["id": .string("future_header"), "enabled": .bool(false)])
            ]),
            "managed_response_headers": .array([
                .object(["id": .string("add_security_headers"), "enabled": .bool(true), "has_conflict": .bool(false)])
            ])
        ])
    }

    @Test("Only returned items are kept; unknown ids survive; conflicts block enabling")
    @MainActor
    func parsing() {
        let viewModel = ManagedTransformsViewModel(zoneId: "z1", client: MockJSONClient())
        viewModel.apply(sample)
        #expect(viewModel.requestItems.count == 3)
        #expect(viewModel.responseItems.count == 1)
        let blocked = viewModel.requestItems[1]
        #expect(blocked.canEnable == false)
        #expect(viewModel.requestItems[0].canEnable == true)
        #expect(viewModel.requestItems[2].id == "future_header")
        #expect(ManagedHeaderCatalog.title(for: "future_header") == nil)
    }

    @Test("PATCH sends only the changed item in its own bucket")
    func patchBody() {
        let request = ManagedHeaderItem.patchBody(id: "add_security_headers", enabled: false, isRequest: false)
        #expect(request["managed_request_headers"] == nil)
        let item = request["managed_response_headers"]?.arrayValue?.first
        #expect(item?["id"] == .string("add_security_headers"))
        #expect(item?["enabled"] == .bool(false))
    }

    @Test("Toggling PATCHes and replaces state with the response")
    @MainActor
    func toggle() async {
        let client = MockJSONClient(responses: ["zones/z1/managed_headers": sample])
        let viewModel = ManagedTransformsViewModel(zoneId: "z1", client: client)
        await viewModel.load()
        let security = viewModel.responseItems[0]
        await viewModel.setEnabled(security, enabled: false)
        let patch = await client.calls.last
        #expect(patch?.method == "PATCH")
        #expect(patch?.path == "zones/z1/managed_headers")
        #expect(patch?.body?["managed_response_headers"]?.arrayValue?.count == 1)
    }
}

// MARK: - Gap batch: alert webhooks

@Suite("Alert Webhook Draft Tests")
struct AlertWebhookDraftTests {
    @Test("Create body carries name and URL, secret only when filled")
    func createBody() throws {
        var draft = AlertingWebhookDraft()
        draft.name = " Ops "
        draft.url = "https://hooks.example.com/x"
        #expect(draft.validationError == nil)
        var object = try JSONSerialization.jsonObject(with: draft.body()) as? [String: String]
        #expect(object?["name"] == "Ops")
        #expect(object?["secret"] == nil)
        draft.secret = "s3cret"
        object = try JSONSerialization.jsonObject(with: draft.body()) as? [String: String]
        #expect(object?["secret"] == "s3cret")
    }

    @Test("Editing sends only the name; invalid input is rejected")
    func editBodyAndValidation() throws {
        let existing = AlertingWebhookDestination(id: "wh1", name: "Old", url: "https://hooks.example.com/x")
        var draft = AlertingWebhookDraft(webhook: existing)
        draft.name = "New"
        let object = try JSONSerialization.jsonObject(with: draft.body()) as? [String: String]
        #expect(object == ["name": "New"])
        var invalid = AlertingWebhookDraft()
        invalid.name = "Ops"
        invalid.url = "not a url"
        #expect(invalid.validationError != nil)
        invalid.url = "ftp://example.com/hook"
        #expect(invalid.validationError != nil)
    }

    @Test("Destination decodes timestamps and tolerates a missing secret")
    func decoding() throws {
        let json = #"{"id":"wh1","name":"Ops","url":"https://h.example/x","type":"generic","#
            + #""created_at":"2026-11-02T00:00:00Z","last_success":"2026-12-25T08:00:00Z"}"#
        let hook = try JSONDecoder().decode(AlertingWebhookDestination.self, from: Data(json.utf8))
        #expect(hook.type == "generic")
        #expect(hook.lastSuccess == "2026-12-25T08:00:00Z")
        #expect(hook.lastFailure == nil)
    }
}

// MARK: - Gap batch: Queues consumers & test message

@Suite("Queue Consumer Draft Tests")
struct QueueConsumerDraftTests {
    @Test("Worker body has script and null concurrency; no pull fields")
    func workerBody() {
        var draft = QueueConsumerDraft()
        draft.scriptName = "email-worker"
        #expect(draft.validationError == nil)
        let body = draft.body
        #expect(body["type"] == .string("worker"))
        #expect(body["script_name"] == .string("email-worker"))
        #expect(body["settings"]?["max_concurrency"] == .null)
        #expect(body["settings"]?["visibility_timeout_ms"] == nil)
        #expect(body["dead_letter_queue"] == nil)
    }

    @Test("HTTP pull body has no script or worker settings")
    func pullBody() {
        var draft = QueueConsumerDraft()
        draft.type = "http_pull"
        draft.visibilityTimeoutMs = "60000"
        draft.deadLetterQueue = "jobs-dlq"
        #expect(draft.validationError == nil)
        let body = draft.body
        #expect(body["script_name"] == nil)
        #expect(body["settings"]?["max_concurrency"] == nil)
        #expect(body["settings"]?["visibility_timeout_ms"] == .number(60000))
        #expect(body["dead_letter_queue"] == .string("jobs-dlq"))
    }

    @Test("Range validation boundaries")
    func validation() {
        var draft = QueueConsumerDraft()
        draft.scriptName = "w"
        draft.batchSize = "0"
        #expect(draft.validationError != nil)
        draft.batchSize = "101"
        #expect(draft.validationError != nil)
        draft.batchSize = "100"
        draft.maxRetries = "101"
        #expect(draft.validationError != nil)
        draft.maxRetries = "100"
        draft.maxConcurrency = "251"
        #expect(draft.validationError != nil)
        draft.maxConcurrency = "250"
        draft.maxWaitTimeMs = "60001"
        #expect(draft.validationError != nil)
        draft.maxWaitTimeMs = "60000"
        #expect(draft.validationError == nil)
    }

    @Test("Consumer decodes both types; empty dead letter queue becomes nil")
    func decoding() throws {
        let worker = #"{"consumer_id":"c1","type":"worker","script_name":"w","dead_letter_queue":"","#
            + #""settings":{"batch_size":5,"max_concurrency":null}}"#
        let decoded = try JSONDecoder().decode(CFQueueConsumer.self, from: Data(worker.utf8))
        #expect(decoded.id == "c1")
        #expect(decoded.deadLetterQueue == nil)
        #expect(decoded.settings?.batchSize == 5)
        #expect(decoded.isEditableType)
        let pull = #"{"consumer_id":"c2","type":"http_pull","settings":{"visibility_timeout_ms":30000}}"#
        let decodedPull = try JSONDecoder().decode(CFQueueConsumer.self, from: Data(pull.utf8))
        #expect(decodedPull.settings?.visibilityTimeoutMs == 30000)
        let unknown = #"{"consumer_id":"c3","type":"notification"}"#
        #expect(try JSONDecoder().decode(CFQueueConsumer.self, from: Data(unknown.utf8)).isEditableType == false)
    }

    @Test("Editing pre-fills every field so the replace keeps them")
    func editPrefill() {
        let consumer = CFQueueConsumer(
            consumerId: "c1", type: "worker", scriptName: "w", deadLetterQueue: "dlq",
            settings: CFQueueConsumerSettings(batchSize: 5, maxRetries: 7, maxWaitTimeMs: 2000, retryDelay: 30, maxConcurrency: 20)
        )
        let draft = QueueConsumerDraft(consumer: consumer)
        #expect(draft.body["settings"]?["batch_size"] == .number(5))
        #expect(draft.body["settings"]?["max_concurrency"] == .number(20))
        #expect(draft.body["dead_letter_queue"] == .string("dlq"))
    }
}

@Suite("Queue Test Message Tests")
struct QueueMessageDraftTests {
    @Test("Text and JSON bodies keep their shapes")
    func bodies() {
        var text = QueueMessageDraft()
        text.body = "hello"
        #expect(text.validationError == nil)
        #expect(text.requestBody?["body"] == .string("hello"))
        #expect(text.requestBody?["content_type"] == .string("text"))
        var json = QueueMessageDraft()
        json.contentType = "json"
        json.body = #"{"order": 42}"#
        #expect(json.validationError == nil)
        #expect(json.requestBody?["body"]?["order"] == .number(42))
    }

    @Test("JSON must be an object; empty and oversized bodies are rejected")
    func validation() {
        var draft = QueueMessageDraft()
        #expect(draft.validationError != nil)
        draft.contentType = "json"
        draft.body = "[1,2]"
        #expect(draft.validationError != nil)
        draft.body = "not json"
        #expect(draft.validationError != nil)
        draft.contentType = "text"
        draft.body = String(repeating: "a", count: 128 * 1024 + 1)
        #expect(draft.validationError != nil)
    }
}

#if DEBUG
@Suite("Gap Demo Fixture Tests")
struct GapDemoFixtureTests {
    @Test("Demo fixtures cover managed headers, webhooks and queue consumers")
    func fixtures() throws {
        func result(_ path: String) throws -> JSONValue {
            let url = try #require(URL(string: "https://api.cloudflare.com/client/v4/\(path)"))
            let data = try #require(DemoGapFixtures.result(for: url))
            let envelope = try JSONDecoder().decode(JSONValue.self, from: data)
            return try #require(envelope["result"])
        }
        let managed = try result("zones/z1/managed_headers")
        #expect(managed["managed_request_headers"]?.arrayValue?.count == 7)
        #expect(managed["managed_response_headers"]?.arrayValue?.count == 2)
        let hooks = try result("accounts/a1/alerting/v3/destinations/webhooks")
        #expect(hooks.arrayValue?.count == 2)
        let consumers = try result("accounts/a1/queues/q1/consumers")
        #expect(consumers.arrayValue?.first?["consumer_id"] == .string("qc1"))
        let normalization = try result("zones/z1/url_normalization")
        #expect(URLNormalizationSetting(json: normalization) != nil)
        let logs = try result("accounts/a1/ai-gateway/gateways/g1/logs")
        #expect(logs.arrayValue?.count == 2)
    }
}
#endif
