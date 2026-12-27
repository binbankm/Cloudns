@testable import Cloudns
import Foundation
import Testing

// MARK: - Notification policy draft

@Suite("Alerting Policy Draft Tests")
struct AlertingPolicyDraftTests {
    private let policyJSON = """
    {
      "id": "p1",
      "name": "Origin errors",
      "description": "5xx",
      "enabled": true,
      "alert_type": "http_alert_origin_error",
      "mechanisms": {
        "email": [{"id": "a@example.com"}],
        "webhooks": [{"id": "w1"}],
        "pagerduty": [{"id": "pd1"}]
      },
      "filters": {"zones": ["z1", "z2"]},
      "alert_interval": "30m"
    }
    """

    private func decodePolicy() throws -> AlertingPolicy {
        try JSONDecoder().decode(AlertingPolicy.self, from: Data(policyJSON.utf8))
    }

    @Test("Editing keeps unedited destinations and filters")
    func roundTripPreservesFields() throws {
        let draft = AlertingPolicyDraft(policy: try decodePolicy())
        #expect(draft.emails == ["a@example.com"])
        #expect(draft.webhookIds == ["w1"])
        #expect(draft.filters["zones"] == "z1, z2")

        let body = draft.payload()
        #expect(body["name"] as? String == "Origin errors")
        #expect(body["alert_type"] as? String == "http_alert_origin_error")
        #expect(body["alert_interval"] as? String == "30m")
        let mechanisms = try #require(body["mechanisms"] as? [String: Any])
        #expect((mechanisms["pagerduty"] as? [[String: Any]])?.first?["id"] as? String == "pd1")
        #expect((mechanisms["email"] as? [[String: String]]) == [["id": "a@example.com"]])
        #expect((mechanisms["webhooks"] as? [[String: String]]) == [["id": "w1"]])
        let filters = try #require(body["filters"] as? [String: Any])
        #expect(filters["zones"] as? [String] == ["z1", "z2"])
    }

    @Test("New draft validates name, type and destination")
    func validation() {
        var draft = AlertingPolicyDraft()
        #expect(draft.validationError != nil)
        draft.name = "Test"
        #expect(draft.validationError != nil)
        draft.alertType = "universal_ssl_event_type"
        #expect(draft.validationError != nil)
        draft.emailsText = "not-an-email"
        #expect(draft.validationError != nil)
        draft.emailsText = "ops@example.com"
        #expect(draft.validationError == nil)
    }

    @Test("Empty optional fields are omitted from the body")
    func omitsEmptyOptionals() {
        var draft = AlertingPolicyDraft()
        draft.name = "  Name  "
        draft.alertType = "universal_ssl_event_type"
        draft.webhookIds = ["w2"]
        draft.filters = ["zones": " , "]
        let body = draft.payload()
        #expect(body["name"] as? String == "Name")
        #expect(body["description"] == nil)
        #expect(body["filters"] == nil)
        #expect(body["alert_interval"] == nil)
        #expect(body["enabled"] as? Bool == true)
    }

    @Test("List parsing trims, splits and removes duplicates")
    func parseList() {
        #expect(AlertingPolicyDraft.parseList("a@x.com, b@x.com;A@x.com\nc@x.com ") == ["a@x.com", "b@x.com", "c@x.com"])
        #expect(AlertingPolicyDraft.parseList("  ").isEmpty)
    }

    @Test("Email check")
    func emailCheck() {
        #expect(AlertingPolicyDraft.isValidEmail("ops@example.com"))
        #expect(!AlertingPolicyDraft.isValidEmail("ops@example"))
        #expect(!AlertingPolicyDraft.isValidEmail("@example.com"))
        #expect(!AlertingPolicyDraft.isValidEmail("a@b@c.com"))
    }

    @Test("Filter keys are read from filter_options objects")
    func filterKeys() throws {
        let options = try JSONDecoder().decode([JSONValue].self, from: Data("""
        [{"Key": "zones", "Optional": false}, {"key": "services"}, "ignored", {"Key": "zones"}]
        """.utf8))
        #expect(AlertingFilterKeys.keys(from: options) == ["zones", "services"])
        #expect(AlertingFilterKeys.keys(from: nil).isEmpty)
    }
}
