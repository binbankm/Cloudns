import Foundation

// MARK: - R2 lifecycle rules (Phase 3b)

// GET / PUT accounts/{account_id}/r2/buckets/{bucket_name}/lifecycle
// developers.cloudflare.com/api/resources/r2/subresources/buckets/subresources/lifecycle/methods/update
// PUT replaces the whole rule list. Each rule: id, conditions.prefix, enabled, and optional
// deleteObjectsTransition / abortMultipartUploadsTransition / storageClassTransitions whose
// conditions are { type: "Age", maxAge: seconds } or { type: "Date", date }. storageClass is
// "InfrequentAccess". abortMultipartUploadsTransition only accepts Age. Unknown keys are kept verbatim.

struct R2LifecycleRuleDraft: Identifiable, Equatable, Sendable {
    static let secondsPerDay = 86_400

    var id: String
    var prefix: String
    var enabled: Bool
    /// Days after upload to delete objects; nil = no age-based delete.
    var deleteAfterDays: Int?
    /// Fixed date on which objects are deleted (Date condition); nil = none.
    /// Mutually exclusive with `deleteAfterDays` — the API takes one condition per transition.
    var deleteOnDate: Date?
    /// Days to abort incomplete multipart uploads; nil = none. The API only accepts Age here.
    var abortMultipartAfterDays: Int?
    /// Days after upload to move objects to Infrequent Access; nil = none.
    var infrequentAccessAfterDays: Int?
    /// Fixed date on which objects move to Infrequent Access; nil = none.
    var infrequentAccessOnDate: Date?
    /// Original JSON, so unknown keys survive an edit.
    let raw: [String: JSONValue]

    init(id: String = "", prefix: String = "", enabled: Bool = true,
         deleteAfterDays: Int? = nil, deleteOnDate: Date? = nil,
         abortMultipartAfterDays: Int? = nil,
         infrequentAccessAfterDays: Int? = nil, infrequentAccessOnDate: Date? = nil) {
        self.id = id
        self.prefix = prefix
        self.enabled = enabled
        self.deleteAfterDays = deleteAfterDays
        self.deleteOnDate = deleteOnDate
        self.abortMultipartAfterDays = abortMultipartAfterDays
        self.infrequentAccessAfterDays = infrequentAccessAfterDays
        self.infrequentAccessOnDate = infrequentAccessOnDate
        self.raw = [:]
    }

    init(json: JSONValue) {
        let dict = json.objectValue ?? [:]
        raw = dict
        id = dict["id"]?.stringValue ?? ""
        prefix = dict["conditions"]?["prefix"]?.stringValue ?? ""
        enabled = dict["enabled"]?.boolValue ?? true
        let deleteCondition = dict["deleteObjectsTransition"]?["condition"]
        deleteAfterDays = Self.ageDays(deleteCondition)
        deleteOnDate = Self.conditionDate(deleteCondition)
        abortMultipartAfterDays = Self.ageDays(dict["abortMultipartUploadsTransition"]?["condition"])
        let transitions = dict["storageClassTransitions"]?.arrayValue ?? []
        let infrequent = transitions.first { $0["storageClass"]?.stringValue == "InfrequentAccess" }
        infrequentAccessAfterDays = Self.ageDays(infrequent?["condition"])
        infrequentAccessOnDate = Self.conditionDate(infrequent?["condition"])
    }

    private static func ageDays(_ condition: JSONValue?) -> Int? {
        guard condition?["type"]?.stringValue == "Age", let seconds = condition?["maxAge"]?.intValue else { return nil }
        return seconds / secondsPerDay
    }

    private static func conditionDate(_ condition: JSONValue?) -> Date? {
        guard condition?["type"]?.stringValue == "Date", let text = condition?["date"]?.stringValue else { return nil }
        return parseDate(text)
    }

    /// Accepts RFC 3339 with or without fractional seconds (documented `format: date-time`).
    static func parseDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    /// The picked calendar day as midnight UTC, e.g. "2027-01-01T00:00:00Z".
    static func formatDate(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let midnight = utc.date(from: parts) ?? date
        return ISO8601DateFormatter().string(from: midnight)
    }

    /// True when any transition uses a date condition.
    var hasDateCondition: Bool { deleteOnDate != nil || infrequentAccessOnDate != nil }

    var validationError: String? {
        if id.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(localized: "Enter a rule name.")
        }
        let deleteHasBoth = deleteAfterDays != nil && deleteOnDate != nil
        let moveHasBoth = infrequentAccessAfterDays != nil && infrequentAccessOnDate != nil
        if deleteHasBoth || moveHasBoth {
            return String(localized: "Each action can use either days or a date, not both.")
        }
        let days = [deleteAfterDays, abortMultipartAfterDays, infrequentAccessAfterDays].compactMap { $0 }
        if days.isEmpty, !hasDateCondition {
            return String(localized: "Choose at least one action for this rule.")
        }
        if days.contains(where: { $0 < 1 }) {
            return String(localized: "Days must be 1 or more.")
        }
        if let delete = deleteAfterDays, let move = infrequentAccessAfterDays, move >= delete {
            return String(localized: "Move to Infrequent Access must happen before objects are deleted.")
        }
        if let delete = deleteOnDate, let move = infrequentAccessOnDate,
           Self.formatDate(move) >= Self.formatDate(delete) {
            return String(localized: "Move to Infrequent Access must happen before objects are deleted.")
        }
        return nil
    }

    private static func ageCondition(days: Int) -> JSONValue {
        .object(["type": .string("Age"), "maxAge": .number(Double(days * secondsPerDay))])
    }

    /// Keeps the original Date condition verbatim when the day did not change.
    private static func dateCondition(_ date: Date, original: JSONValue?) -> JSONValue {
        if let original, let old = conditionDate(original), formatDate(old) == formatDate(date) {
            return original
        }
        return .object(["type": .string("Date"), "date": .string(formatDate(date))])
    }

    var json: JSONValue {
        var dict = raw
        dict["id"] = .string(id.trimmingCharacters(in: .whitespaces))
        var conditions = raw["conditions"]?.objectValue ?? [:]
        conditions["prefix"] = .string(prefix)
        dict["conditions"] = .object(conditions)
        dict["enabled"] = .bool(enabled)

        if let days = deleteAfterDays {
            dict["deleteObjectsTransition"] = .object(["condition": Self.ageCondition(days: days)])
        } else if let date = deleteOnDate {
            let original = raw["deleteObjectsTransition"]?["condition"]
            dict["deleteObjectsTransition"] = .object(["condition": Self.dateCondition(date, original: original)])
        } else {
            dict.removeValue(forKey: "deleteObjectsTransition")
        }

        if let days = abortMultipartAfterDays {
            dict["abortMultipartUploadsTransition"] = .object(["condition": Self.ageCondition(days: days)])
        } else {
            dict.removeValue(forKey: "abortMultipartUploadsTransition")
        }

        let original = raw["storageClassTransitions"]?.arrayValue ?? []
        let originalInfrequent = original.first { $0["storageClass"]?.stringValue == "InfrequentAccess" }?["condition"]
        var transitions = original.filter { $0["storageClass"]?.stringValue != "InfrequentAccess" }
        if let days = infrequentAccessAfterDays {
            transitions.append(.object(["condition": Self.ageCondition(days: days), "storageClass": .string("InfrequentAccess")]))
        } else if let date = infrequentAccessOnDate {
            transitions.append(.object([
                "condition": Self.dateCondition(date, original: originalInfrequent),
                "storageClass": .string("InfrequentAccess")
            ]))
        }
        if transitions.isEmpty {
            dict.removeValue(forKey: "storageClassTransitions")
        } else {
            dict["storageClassTransitions"] = .array(transitions)
        }
        return .object(dict)
    }
}

enum R2LifecyclePayload {
    static func parse(_ result: JSONValue) -> [R2LifecycleRuleDraft] {
        (result["rules"]?.arrayValue ?? []).map(R2LifecycleRuleDraft.init(json:))
    }

    static func body(rules: [R2LifecycleRuleDraft]) -> JSONValue {
        .object(["rules": .array(rules.map(\.json))])
    }
}

// MARK: - R2 custom domain attach (Phase 3b)

// POST accounts/{account_id}/r2/buckets/{bucket_name}/domains/custom
//   body: domain, enabled, zoneId (required), minTLS (optional "1.0"…"1.3").
// PUT  …/domains/custom/{domain}  body: enabled, minTLS (both optional).
// developers.cloudflare.com/api/resources/r2/subresources/buckets/subresources/domains/subresources/custom/methods/create

struct R2CustomDomainDraft: Equatable, Sendable {
    static let tlsVersions = ["1.0", "1.1", "1.2", "1.3"]

    var subdomain = ""
    var zoneId = ""
    var zoneName = ""
    var enabled = true
    var minTLS = "1.0"

    /// Full hostname: "sub.zone" or the zone apex when the subdomain is blank.
    var hostname: String {
        let sub = subdomain.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return sub.isEmpty ? zoneName : "\(sub).\(zoneName)"
    }

    var validationError: String? {
        if zoneId.isEmpty || zoneName.isEmpty {
            return String(localized: "Choose the domain (zone) this hostname belongs to.")
        }
        let sub = subdomain.trimmingCharacters(in: .whitespaces)
        if sub.contains(" ") || sub.contains("/") || sub.contains("*") {
            return String(localized: "The subdomain contains invalid characters.")
        }
        return nil
    }

    var createBody: [String: Any] {
        ["domain": hostname, "zoneId": zoneId, "enabled": enabled, "minTLS": minTLS]
    }
}
