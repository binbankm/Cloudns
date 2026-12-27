import Foundation

struct IPAccessRule: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let mode: String // "block", "challenge", "js_challenge", "managed_challenge", "whitelist" (allow)
    let notes: String?
    let configuration: IPAccessRuleConfiguration
    let created_on: String?
    let modified_on: String?

    init(id: String, mode: String = "block", configuration: IPAccessRuleConfiguration, notes: String? = nil) {
        self.id = id
        self.mode = mode
        self.notes = notes
        self.configuration = configuration
        self.created_on = nil
        self.modified_on = nil
    }
}

struct IPAccessRuleConfiguration: Codable, Equatable, Sendable {
    let target: String // "ip", "ip_range", "asn", "country"
    let value: String // The actual IP, CIDR, AS number, or 2-letter country code
}

// MARK: - IPAccessRuleEdit

enum IPAccessRuleEdit {
    /// Body for "Update an IP Access rule": `configuration` (unchanged), `mode` and `notes`.
    /// An empty `notes` string clears the notes.
    static func payload(rule: IPAccessRule, mode: String, notes: String) -> [String: Any] {
        [
            "mode": mode,
            "configuration": ["target": rule.configuration.target, "value": rule.configuration.value],
            "notes": notes.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
    }
}
