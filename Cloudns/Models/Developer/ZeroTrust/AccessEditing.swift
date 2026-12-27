import Foundation

// MARK: - Access editing (Phase 3b)

// Update endpoints are PUT (full replace), so edits start from the raw GET result and only
// touch the fields the editor owns. Docs:
//   PUT accounts/{account_id}/access/apps/{app_id}
//   POST/PUT/DELETE accounts/{account_id}/access/apps/{app_id}/policies[/{policy_id}]

extension JSONValue {
    var objectValue: [String: JSONValue]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let items) = self { return items }
        return nil
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        // Int(value) traps out of range; exact conversion also rejects fractions.
        if case .number(let value) = self { return Int(exactly: value) }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        objectValue?[key]
    }
}

/// One include / exclude / require selector. Types the editor does not understand are kept verbatim.
struct AccessRuleDraft: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case email, emailDomain, everyone, ip, country, other
    }

    let id: UUID
    var kind: Kind
    var value: String
    /// Original JSON for `.other` rules (e.g. groups, service tokens, IdP groups).
    var raw: JSONValue?

    init(id: UUID = UUID(), kind: Kind, value: String = "", raw: JSONValue? = nil) {
        self.id = id
        self.kind = kind
        self.value = value
        self.raw = raw
    }

    init(json: JSONValue) {
        let dict = json.objectValue ?? [:]
        if let email = dict["email"]?["email"]?.stringValue {
            self.init(kind: .email, value: email)
        } else if let domain = dict["email_domain"]?["domain"]?.stringValue {
            self.init(kind: .emailDomain, value: domain)
        } else if dict["everyone"] != nil {
            self.init(kind: .everyone)
        } else if let ip = dict["ip"]?["ip"]?.stringValue {
            self.init(kind: .ip, value: ip)
        } else if let country = dict["geo"]?["country_code"]?.stringValue {
            self.init(kind: .country, value: country)
        } else {
            self.init(kind: .other, value: dict.keys.sorted().first ?? "", raw: json)
        }
    }

    var isWellFormed: Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .email:
            let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
            return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".")
                && !trimmed.contains(" ")
        case .emailDomain:
            return trimmed.contains(".") && !trimmed.contains("@") && !trimmed.contains(" ")
                && !trimmed.hasPrefix(".") && !trimmed.hasSuffix(".")
        case .everyone, .other:
            return true
        case .ip:
            return !trimmed.isEmpty && !trimmed.contains(" ")
        case .country:
            return trimmed.count == 2 && trimmed.allSatisfy { $0.isLetter && $0.isASCII }
        }
    }

    /// nil when the row is incomplete (blank value) so it is dropped from the payload.
    var json: JSONValue? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        switch kind {
        case .email:
            return trimmed.isEmpty ? nil : .object(["email": .object(["email": .string(trimmed)])])
        case .emailDomain:
            return trimmed.isEmpty ? nil : .object(["email_domain": .object(["domain": .string(trimmed)])])
        case .everyone:
            return .object(["everyone": .object([:])])
        case .ip:
            return trimmed.isEmpty ? nil : .object(["ip": .object(["ip": .string(trimmed)])])
        case .country:
            return trimmed.isEmpty ? nil : .object(["geo": .object(["country_code": .string(trimmed.uppercased())])])
        case .other:
            return raw
        }
    }
}

struct AccessPolicyDraft: Equatable, Sendable {
    /// Request fields documented for app policies; everything else in the GET result is dropped.
    static let writableKeys: Set<String> = [
        "decision", "include", "exclude", "require", "name", "precedence", "session_duration",
        "approval_groups", "approval_required", "isolation_required", "purpose_justification_prompt",
        "purpose_justification_required", "mfa_config", "connection_rules", "policy_resolution_account_id"
    ]

    var name: String = ""
    var decision: String = "allow"
    var sessionDuration: String = ""
    var precedence: Int?
    var include: [AccessRuleDraft] = [AccessRuleDraft(kind: .email)]
    var exclude: [AccessRuleDraft] = []
    var require: [AccessRuleDraft] = []
    var raw: [String: JSONValue] = [:]
    var isReusable = false
    /// Number of applications using this policy (reusable policies only, from `app_count`).
    var appCount: Int?

    init() {}

    init(raw json: JSONValue) {
        let dict = json.objectValue ?? [:]
        raw = dict
        name = dict["name"]?.stringValue ?? ""
        decision = dict["decision"]?.stringValue ?? "allow"
        sessionDuration = dict["session_duration"]?.stringValue ?? ""
        precedence = dict["precedence"]?.intValue
        include = (dict["include"]?.arrayValue ?? []).map(AccessRuleDraft.init(json:))
        exclude = (dict["exclude"]?.arrayValue ?? []).map(AccessRuleDraft.init(json:))
        require = (dict["require"]?.arrayValue ?? []).map(AccessRuleDraft.init(json:))
        isReusable = dict["reusable"]?.boolValue ?? false
        appCount = dict["app_count"]?.intValue
    }

    var isValid: Bool {
        // Every row must be complete and well-formed: a blank or invalid
        // row used to be dropped silently, narrowing include or widening
        // the policy by removing an exclude/require condition.
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && include.contains { $0.json != nil }
            && (include + exclude + require).allSatisfy(\.isWellFormed)
    }

    func payload() -> JSONValue {
        var body = raw.filter { Self.writableKeys.contains($0.key) }
        body["name"] = .string(name.trimmingCharacters(in: .whitespaces))
        body["decision"] = .string(decision)
        body["include"] = .array(include.compactMap(\.json))
        body["exclude"] = .array(exclude.compactMap(\.json))
        body["require"] = .array(require.compactMap(\.json))
        let duration = sessionDuration.trimmingCharacters(in: .whitespaces)
        if duration.isEmpty {
            body.removeValue(forKey: "session_duration")
        } else {
            body["session_duration"] = .string(duration)
        }
        if let precedence {
            body["precedence"] = .number(Double(precedence))
        }
        return .object(body)
    }

    /// Body for the reusable-policy endpoint: the same fields minus `precedence`, which is an
    /// app-level link property and not a documented reusable-policy body parameter.
    func reusablePayload() -> JSONValue {
        var body = payload().objectValue ?? [:]
        body.removeValue(forKey: "precedence")
        return .object(body)
    }
}

enum AccessAppEditPayload {
    static let readOnlyKeys: Set<String> = ["id", "uid", "aud", "created_at", "updated_at"]

    /// Merges the editable fields into the GET result for a PUT. Policies become `{id, precedence}` links
    /// (documented access_app_policy_link) so attached policies are kept, and a renamed domain is
    /// carried into `destinations` / `self_hosted_domains`.
    static func build(
        raw: JSONValue,
        name: String,
        domain: String,
        sessionDuration: String,
        appLauncherVisible: Bool?
    ) -> JSONValue {
        var body = (raw.objectValue ?? [:]).filter { !readOnlyKeys.contains($0.key) }
        let oldDomain = body["domain"]?.stringValue
        let newDomain = domain.trimmingCharacters(in: .whitespaces)
        body["name"] = .string(name.trimmingCharacters(in: .whitespaces))
        if !newDomain.isEmpty {
            body["domain"] = .string(newDomain)
        }
        let duration = sessionDuration.trimmingCharacters(in: .whitespaces)
        if !duration.isEmpty {
            body["session_duration"] = .string(duration)
        }
        if let appLauncherVisible {
            body["app_launcher_visible"] = .bool(appLauncherVisible)
        }
        if let policies = body["policies"]?.arrayValue {
            body["policies"] = .array(policies.compactMap(policyLink(_:)))
        }
        if let oldDomain, !newDomain.isEmpty, oldDomain != newDomain {
            if let destinations = body["destinations"]?.arrayValue {
                body["destinations"] = .array(destinations.map { dest in
                    guard var obj = dest.objectValue, obj["uri"]?.stringValue == oldDomain else { return dest }
                    obj["uri"] = .string(newDomain)
                    return .object(obj)
                })
            }
            if let domains = body["self_hosted_domains"]?.arrayValue {
                body["self_hosted_domains"] = .array(domains.map { $0.stringValue == oldDomain ? .string(newDomain) : $0 })
            }
        }
        return .object(body)
    }

    static func policyLink(_ policy: JSONValue) -> JSONValue? {
        if case .string = policy { return policy }
        guard let obj = policy.objectValue, let id = obj["id"] else { return nil }
        var link: [String: JSONValue] = ["id": id]
        if let precedence = obj["precedence"] { link["precedence"] = precedence }
        return .object(link)
    }
}
