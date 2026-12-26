import Foundation

// MARK: - Alerting webhook destination draft

//
// `POST accounts/{account_id}/alerting/v3/destinations/webhooks` with `name`, `url` and an
// optional `secret`; `PUT …/webhooks/{webhook_id}` can only change the name (and custom
// headers, which this app does not edit, so they are left out and kept by Cloudflare).
// The URL and secret cannot be changed after creation. `type` is read-only and derived
// from the URL by Cloudflare, so it is never sent. Checked 2026-12-26 against
// developers.cloudflare.com/api/resources/alerting (Global API Key is listed there).

struct AlertingWebhookDraft: Equatable, Sendable {
    var name = ""
    var url = ""
    var secret = ""
    /// Existing destination being renamed; `nil` creates a new one.
    let webhookId: String?

    init(webhook: AlertingWebhookDestination? = nil) {
        webhookId = webhook?.id
        name = webhook?.name ?? ""
        url = webhook?.url ?? ""
    }

    var isNew: Bool { webhookId == nil }

    var validationError: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "Enter a webhook name.")
        }
        if isNew {
            let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let parsed = URL(string: trimmed), let scheme = parsed.scheme?.lowercased(),
                  ["http", "https"].contains(scheme), parsed.host != nil else {
                return String(localized: "Enter a valid webhook URL.")
            }
        }
        return nil
    }

    /// JSON body. Editing sends only the name; a blank secret is omitted on create.
    func body() throws -> Data {
        var object: [String: String] = ["name": name.trimmingCharacters(in: .whitespacesAndNewlines)]
        if isNew {
            object["url"] = url.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedSecret.isEmpty { object["secret"] = trimmedSecret }
        }
        return try JSONSerialization.data(withJSONObject: object)
    }
}
