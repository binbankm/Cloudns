import Foundation

// MARK: - Queue consumer & test message drafts

//
// Checked 2026-12-26 against developers.cloudflare.com/api/resources/queues. Every endpoint
// here lists "API Email + API Key" (Global API Key). A queue has at most one consumer, of one
// type: `worker` (a Worker script) or `http_pull` (an external service pulling over HTTP;
// pulling itself needs an API token, which the editor explains). Updating replaces the whole
// consumer, so edits send every field back. `max_concurrency: null` means the platform maximum.

struct QueueConsumerDraft: Equatable, Sendable {
    var type = "worker"
    var scriptName = ""
    var deadLetterQueue = ""
    var batchSize = "10"
    var maxRetries = "3"
    var retryDelay = "0"
    /// Worker only; empty sends `null` (platform maximum).
    var maxConcurrency = ""
    /// Worker only, milliseconds.
    var maxWaitTimeMs = "5000"
    /// HTTP pull only, milliseconds; empty leaves the server default.
    var visibilityTimeoutMs = ""
    /// Existing consumer being edited; `nil` creates one. Type and script are locked on edit:
    /// switching type means deleting first (official constraint).
    let consumerId: String?

    init(consumer: CFQueueConsumer? = nil) {
        consumerId = consumer?.consumerId
        type = consumer?.type ?? "worker"
        scriptName = consumer?.scriptName ?? ""
        deadLetterQueue = consumer?.deadLetterQueue ?? ""
        let settings = consumer?.settings
        batchSize = settings?.batchSize.map(String.init) ?? "10"
        maxRetries = settings?.maxRetries.map(String.init) ?? "3"
        retryDelay = settings?.retryDelay.map(String.init) ?? "0"
        maxConcurrency = settings?.maxConcurrency.map(String.init) ?? ""
        maxWaitTimeMs = settings?.maxWaitTimeMs.map(String.init) ?? "5000"
        visibilityTimeoutMs = settings?.visibilityTimeoutMs.map(String.init) ?? ""
    }

    var isNew: Bool { consumerId == nil }
    var isWorker: Bool { type == "worker" }
    /// Unknown types (for example `notification`) are shown read-only, never edited.
    var isEditableType: Bool { ["worker", "http_pull"].contains(type) }

    private func number(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces))
    }

    var validationError: String? {
        if isWorker, scriptName.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(localized: "Choose a Worker.")
        }
        guard let batch = number(batchSize), (1 ... 100).contains(batch) else {
            return String(localized: "Batch size must be between 1 and 100.")
        }
        guard let retries = number(maxRetries), (0 ... 100).contains(retries) else {
            return String(localized: "Max retries must be between 0 and 100.")
        }
        guard let delay = number(retryDelay), delay >= 0 else {
            return String(localized: "Retry delay must not be negative.")
        }
        if isWorker {
            if !maxConcurrency.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let concurrency = number(maxConcurrency), (1 ... 250).contains(concurrency) else {
                    return String(localized: "Max concurrency must be between 1 and 250.")
                }
            }
            guard let wait = number(maxWaitTimeMs), (0 ... 60000).contains(wait) else {
                return String(localized: "Batch wait must be between 0 and 60000 ms.")
            }
        } else if !visibilityTimeoutMs.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let timeout = number(visibilityTimeoutMs), (0 ... 43200000).contains(timeout) else {
                return String(localized: "Visibility timeout must be between 0 and 43200000 ms.")
            }
        }
        return nil
    }

    /// Full create/update body. Fields of the other type are never sent.
    var body: JSONValue {
        var settings: [String: JSONValue] = [
            "batch_size": .number(Double(number(batchSize) ?? 10)),
            "max_retries": .number(Double(number(maxRetries) ?? 3)),
            "retry_delay": .number(Double(number(retryDelay) ?? 0))
        ]
        var object: [String: JSONValue] = ["type": .string(type)]
        if isWorker {
            object["script_name"] = .string(scriptName.trimmingCharacters(in: .whitespaces))
            settings["max_wait_time_ms"] = .number(Double(number(maxWaitTimeMs) ?? 5000))
            settings["max_concurrency"] = number(maxConcurrency).map { .number(Double($0)) } ?? .null
        } else if let timeout = number(visibilityTimeoutMs) {
            settings["visibility_timeout_ms"] = .number(Double(timeout))
        }
        let deadLetter = deadLetterQueue.trimmingCharacters(in: .whitespaces)
        if !deadLetter.isEmpty {
            object["dead_letter_queue"] = .string(deadLetter)
        } else if !isNew {
            // Clearing is not documented; send the empty string and let Cloudflare decide.
            object["dead_letter_queue"] = .string("")
        }
        object["settings"] = .object(settings)
        return .object(object)
    }
}

// MARK: Test message

struct QueueMessageDraft: Equatable, Sendable {
    var contentType = "text"
    var body = ""
    var delaySeconds = 0

    var validationError: String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return String(localized: "Enter a message body.")
        }
        if body.utf8.count > 128 * 1024 {
            return String(localized: "The message is larger than 128 KB.")
        }
        if contentType == "json" {
            guard let data = trimmed.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data),
                  parsed is [String: Any] else {
                return String(localized: "The body must be a valid JSON object.")
            }
        }
        return nil
    }

    /// `POST …/messages` body; JSON bodies are sent as an object, text as a string.
    var requestBody: JSONValue? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        var object: [String: JSONValue] = [
            "content_type": .string(contentType),
            "delay_seconds": .number(Double(delaySeconds))
        ]
        if contentType == "json" {
            guard let data = trimmed.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
                  case .object = decoded else { return nil }
            object["body"] = decoded
        } else {
            object["body"] = .string(body)
        }
        return .object(object)
    }
}
