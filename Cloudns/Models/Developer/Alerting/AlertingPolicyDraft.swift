import Foundation

// MARK: - AlertingPolicyDraft

/// Editable form of a Notification policy and the JSON body for create (POST) / update (PUT).
///
/// Source: developers.cloudflare.com/api/resources/alerting/subresources/policies/methods/create and
/// .../update. `name`, `alert_type` and `mechanisms` are required; mechanism IDs are the email
/// address for `email` and the destination UUID for `webhooks`; `filters` values are arrays of strings.
/// Destinations and filters the app does not edit (e.g. PagerDuty) are sent back unchanged.
struct AlertingPolicyDraft: Equatable, Sendable {
    var name = ""
    var description = ""
    var alertType = ""
    var enabled = true
    var emailsText = ""
    var webhookIds: Set<String> = []
    /// Filter name → comma-separated values as typed; split into string arrays when saving.
    var filters: [String: String] = [:]
    var alertInterval: String?
    var preservedMechanisms: [String: JSONValue] = [:]
    var preservedFilters: [String: JSONValue] = [:]
    /// Original filter values, so an unchanged filter is sent back exactly
    /// (values containing commas/spaces must not be split by the
    /// comma-separated editor text, e.g. when only toggling `enabled`).
    var originalFilterValues: [String: [String]] = [:]
    /// Original mechanism entries by kind then id, keeping any extra fields.
    var originalMechanismItems: [String: [String: JSONValue]] = [:]

    init() {}

    init(policy: AlertingPolicy) {
        name = policy.name ?? ""
        description = policy.description ?? ""
        alertType = policy.alertType ?? ""
        enabled = policy.isEnabled
        alertInterval = policy.alertInterval

        if case .object(let mechanisms)? = policy.mechanisms {
            for (key, value) in mechanisms {
                switch key {
                case "email":
                    emailsText = Self.ids(in: value).joined(separator: ", ")
                    originalMechanismItems[key] = Self.itemsById(in: value)
                case "webhooks":
                    webhookIds = Set(Self.ids(in: value))
                    originalMechanismItems[key] = Self.itemsById(in: value)
                default:
                    preservedMechanisms[key] = value
                }
            }
        }
        if case .object(let filterObject)? = policy.filters {
            for (key, value) in filterObject {
                if let strings = Self.strings(in: value) {
                    filters[key] = strings.joined(separator: ", ")
                    originalFilterValues[key] = strings
                } else {
                    preservedFilters[key] = value
                }
            }
        }
    }

    var emails: [String] {
        Self.parseList(emailsText)
    }

    /// First problem that blocks saving, `nil` when the draft can be sent.
    var validationError: String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(localized: "Enter a policy name.")
        }
        if alertType.isEmpty {
            return String(localized: "Choose an alert type.")
        }
        if let invalid = emails.first(where: { !Self.isValidEmail($0) }) {
            return String(localized: "Invalid email address: \(invalid)")
        }
        if emails.isEmpty && webhookIds.isEmpty && preservedMechanisms.isEmpty {
            return String(localized: "Add at least one email address or webhook.")
        }
        return nil
    }

    func payload() -> [String: Any] {
        var mechanisms: [String: Any] = preservedMechanisms.mapValues(\.foundationObject)
        if !emails.isEmpty {
            mechanisms["email"] = emails.map { mechanismItem(kind: "email", id: $0) }
        }
        if !webhookIds.isEmpty {
            mechanisms["webhooks"] = webhookIds.sorted().map { mechanismItem(kind: "webhooks", id: $0) }
        }

        var body: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "alert_type": alertType,
            "enabled": enabled,
            "mechanisms": mechanisms
        ]
        let trimmedDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedDescription.isEmpty {
            body["description"] = trimmedDescription
        }
        var filterBody: [String: Any] = preservedFilters.mapValues(\.foundationObject)
        for (key, text) in filters {
            if let original = originalFilterValues[key],
               text == original.joined(separator: ", ") {
                filterBody[key] = original
                continue
            }
            let values = Self.parseList(text)
            if !values.isEmpty {
                filterBody[key] = values
            }
        }
        if !filterBody.isEmpty {
            body["filters"] = filterBody
        }
        if let alertInterval, !alertInterval.isEmpty {
            body["alert_interval"] = alertInterval
        }
        return body
    }

    func body() throws -> Data {
        try JSONSerialization.data(withJSONObject: payload())
    }

    // MARK: Helpers

    /// Splits on commas, semicolons, whitespace and new lines; trims and removes duplicates, keeping order.
    static func parseList(_ text: String) -> [String] {
        var seen = Set<String>()
        return text
            .components(separatedBy: CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    static func isValidEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") && !value.contains(" ")
    }

    private func mechanismItem(kind: String, id: String) -> Any {
        if let original = originalMechanismItems[kind]?[id] {
            return original.foundationObject
        }
        return ["id": id]
    }

    private static func itemsById(in value: JSONValue) -> [String: JSONValue] {
        guard case .array(let items) = value else { return [:] }
        var result: [String: JSONValue] = [:]
        for item in items {
            if case .object(let object) = item, case .string(let id)? = object["id"] {
                result[id] = item
            }
        }
        return result
    }

    private static func ids(in value: JSONValue) -> [String] {
        guard case .array(let items) = value else { return [] }
        return items.compactMap { item in
            if case .object(let object) = item, case .string(let id)? = object["id"] { return id }
            return nil
        }
    }

    private static func strings(in value: JSONValue) -> [String]? {
        guard case .array(let items) = value else { return nil }
        var result: [String] = []
        for item in items {
            guard case .string(let string) = item else { return nil }
            result.append(string)
        }
        return result
    }
}

// MARK: - AlertingFilterKeys

enum AlertingFilterKeys {
    /// Filter names offered for an alert type, read from `filter_options`.
    ///
    /// Heuristic: the docs type `filter_options` as "array of unknown". Objects with a `Key` / `key`
    /// string are read as filter names; anything else is ignored and the user can type a name.
    static func keys(from options: [JSONValue]?) -> [String] {
        var result: [String] = []
        for option in options ?? [] {
            guard case .object(let object) = option else { continue }
            for field in ["Key", "key"] {
                if case .string(let key)? = object[field], !key.isEmpty, !result.contains(key) {
                    result.append(key)
                }
            }
        }
        return result
    }
}
