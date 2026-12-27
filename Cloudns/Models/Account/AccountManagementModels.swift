import Foundation

// MARK: - Registrar domains (Phase 3b)

// GET  accounts/{account_id}/registrar/domains
// GET  accounts/{account_id}/registrar/domains/{domain_name}
// PUT  accounts/{account_id}/registrar/domains/{domain_name}   body: auto_renew / locked / privacy
// developers.cloudflare.com/api/resources/registrar/subresources/domains/ (checked 2026-12-24).
// Authorization lists both API Token and "API Email + API Key".

struct RegistrarDomain: Identifiable, Equatable, Sendable {
    let name: String
    let autoRenew: Bool
    let locked: Bool
    let privacy: Bool
    /// Whether the API actually reported each flag. A missing flag must not be
    /// displayed (or toggled) as a confident "off".
    let autoRenewKnown: Bool
    let lockedKnown: Bool
    let privacyKnown: Bool
    let expiresAt: String?
    let createdAt: String?
    let currentRegistrar: String?
    let status: String?
    let nameservers: [String]

    var id: String { name }

    init?(json: JSONValue) {
        guard let name = json["name"]?.stringValue ?? json["id"]?.stringValue, !name.isEmpty else { return nil }
        self.name = name
        autoRenew = json["auto_renew"]?.boolValue ?? false
        locked = json["locked"]?.boolValue ?? false
        privacy = json["privacy"]?.boolValue ?? false
        autoRenewKnown = json["auto_renew"]?.boolValue != nil
        lockedKnown = json["locked"]?.boolValue != nil
        privacyKnown = json["privacy"]?.boolValue != nil
        expiresAt = json["expires_at"]?.stringValue
        createdAt = json["created_at"]?.stringValue
        currentRegistrar = json["current_registrar"]?.stringValue
        status = json["last_known_status"]?.stringValue ?? json["status"]?.stringValue
        nameservers = (json["name_servers"]?.arrayValue ?? []).compactMap(\.stringValue)
    }

    /// Days until expiry, negative when already expired. nil when the date is missing or unparsable.
    func daysUntilExpiry(now: Date = Date()) -> Int? {
        guard let date = CloudflareFeatureCatalog.parseISO8601(expiresAt) else { return nil }
        return Calendar(identifier: .gregorian).dateComponents([.day], from: now, to: date).day
    }
}

/// One registrar flag change. Each toggle is sent on its own after confirmation.
enum RegistrarDomainSetting: String, CaseIterable, Sendable {
    case autoRenew = "auto_renew"
    case locked
    case privacy

    func body(_ value: Bool) -> JSONValue {
        .object([rawValue: .bool(value)])
    }
}

// MARK: - Account members and roles (Phase 3b)

// GET/POST accounts/{account_id}/members, PUT/DELETE accounts/{account_id}/members/{member_id}
// GET accounts/{account_id}/roles
// developers.cloudflare.com/api/resources/accounts/subresources/members/ (checked 2026-12-24).
// Update "with Account Roles" takes full role objects; members managed with policies are shown read-only.

struct AccountRole: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
    /// Full role object from `GET /roles`, sent back unchanged when updating a member.
    let raw: JSONValue

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        name = json["name"]?.stringValue ?? id
        description = json["description"]?.stringValue ?? ""
        raw = json
    }
}

struct AccountMember: Identifiable, Equatable, Sendable {
    let id: String
    let email: String
    let firstName: String?
    let lastName: String?
    let status: String
    let twoFactorEnabled: Bool?
    let roles: [AccountRole]
    let policyCount: Int

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        let user = json["user"]
        email = user?["email"]?.stringValue ?? json["email"]?.stringValue ?? ""
        firstName = user?["first_name"]?.stringValue
        lastName = user?["last_name"]?.stringValue
        // No status reported is unknown, not "pending".
        status = json["status"]?.stringValue ?? ""
        twoFactorEnabled = user?["two_factor_authentication_enabled"]?.boolValue
        roles = (json["roles"]?.arrayValue ?? []).compactMap(AccountRole.init(json:))
        policyCount = json["policies"]?.arrayValue?.count ?? 0
    }

    var displayName: String {
        let full = [firstName, lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? email : full
    }

    var isPending: Bool { status == "pending" }

    var isAccepted: Bool { status == "accepted" || status == "active" }

    /// Members granted access through permission policies (no legacy roles) cannot be edited with roles.
    var usesPoliciesOnly: Bool { roles.isEmpty && policyCount > 0 }

    var roleIds: Set<String> { Set(roles.map(\.id)) }
}

enum AccountMemberPayload {
    /// Loose e-mail check: one "@", a sane local part, and dotted domain labels
    /// that neither start nor end with a hyphen or dot.
    static func isValidEmail(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !parts[0].hasPrefix("."), !parts[0].hasSuffix("."), !parts[0].contains("..")
        else { return false }
        let labels = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }

    /// POST body "Add Member with Account Roles": role ids, status pending (invitation e-mail).
    static func inviteBody(email: String, roleIds: [String]) -> JSONValue? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidEmail(trimmed), !roleIds.isEmpty else { return nil }
        return .object([
            "email": .string(trimmed),
            "roles": .array(roleIds.sorted().map(JSONValue.string)),
            "status": .string("pending")
        ])
    }

    /// PUT body "Update Member with Account Roles": full role objects for the selected ids.
    static func rolesBody(selected: Set<String>, available: [AccountRole]) -> JSONValue? {
        let roles = available.filter { selected.contains($0.id) }.map(\.raw)
        guard !roles.isEmpty else { return nil }
        return .object(["roles": .array(roles)])
    }
}
