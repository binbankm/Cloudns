import SwiftUI

// MARK: - APIValueLabel

/// Localized display names for enum-like strings that the Cloudflare API returns as raw values
/// (zone status, setup type, certificate status, tunnel status, deployment status, ...).
///
/// Known values map to a key in `Localizable.xcstrings`; anything else falls back to the raw
/// value made readable (`pending_validation` → `Pending Validation`), so new API values still show up.
extension String {
    /// Zero-width spaces after separators, so long technical text (URLs,
    /// JSON, wirefilter expressions) breaks at `/ . _ - : ,` instead of
    /// mid-word ("exp/ires"). Display only: copy actions keep the raw
    /// value, and text selection may include the zero-width spaces.
    var withBreakOpportunities: String {
        var result = ""
        result.reserveCapacity(count + count / 4)
        for character in self {
            result.append(character)
            if "/._-:,".contains(character) {
                result.append("\u{200B}")
            }
        }
        return result
    }
}

enum APIValueLabel {
    /// Kinds whose raw values mean something different from the shared status table.
    enum Kind {
        case status
        case zoneSetupType
    }

    static func text(_ raw: String, kind: Kind = .status) -> Text {
        if let key = key(for: raw, kind: kind) {
            return Text(LocalizedStringKey(key))
        }
        return Text(verbatim: fallback(raw))
    }

    static func string(_ raw: String, kind: Kind = .status) -> String {
        if let key = key(for: raw, kind: kind) {
            return String(localized: String.LocalizationValue(key))
        }
        return fallback(raw)
    }

    /// Localization key for a raw API value, or `nil` when the value is not known.
    static func key(for raw: String, kind: Kind = .status) -> String? {
        let normalized = normalize(raw)
        switch kind {
        case .status: return statusKeys[normalized]
        case .zoneSetupType: return setupTypeKeys[normalized]
        }
    }

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
    }

    static func fallback(_ raw: String) -> String {
        let spaced = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return spaced.isEmpty ? raw : spaced.capitalized
    }

    // Zone `type`: https://developers.cloudflare.com/api/resources/zones/
    private static let setupTypeKeys: [String: String] = [
        "full": "Full Setup",
        "partial": "Partial (CNAME) Setup",
        "secondary": "Secondary DNS",
        "internal": "Internal"
    ]

    // Shared status / mode values seen across zone, DNSSEC, certificate, tunnel, Pages, R2,
    // Email Routing, Turnstile, Workers tail and IP Access responses.
    private static let statusKeys: [String: String] = [
        "active": "Active",
        "pending": "Pending",
        "initializing": "Initializing",
        "moved": "Moved",
        "deleted": "Deleted",
        "deactivated": "Deactivated",
        "deactivating": "Deactivating",
        "read_only": "Read Only",
        "inactive": "Inactive",
        "healthy": "Healthy",
        "degraded": "Degraded",
        "down": "Down",
        "success": "Success",
        "failure": "Failed",
        "failed": "Failed",
        "canceled": "Canceled",
        "cancelled": "Canceled",
        "idle": "Idle",
        "skipped": "Skipped",
        "verified": "Verified",
        "unverified": "Unverified",
        "pending_validation": "Pending Validation",
        "pending_issuance": "Pending Issuance",
        "pending_deployment": "Pending Deployment",
        "pending_deletion": "Pending Deletion",
        "pending_disabled": "Disabling",
        "backup_issued": "Backup Issued",
        "holding_deployment": "Holding Deployment",
        "expired": "Expired",
        "revoked": "Revoked",
        "disabled": "Disabled",
        "enabled": "Enabled",
        "ready": "Ready",
        "error": "Error",
        "blocked": "Blocked",
        "misconfigured": "Misconfigured",
        "unconfigured": "Unconfigured",
        "locked": "Locked",
        "unlocked": "Unlocked",
        "timed_out": "Timed Out",
        "managed": "Managed",
        "non_interactive": "Non-Interactive",
        "invisible": "Invisible",
        "ok": "Success",
        "exception": "Exception",
        "exceededcpu": "CPU Limit Exceeded",
        "exceeded_cpu": "CPU Limit Exceeded",
        "exceededmemory": "Memory Limit Exceeded",
        "exceeded_memory": "Memory Limit Exceeded",
        "unknown": "Unknown",
        "block": "Block",
        "challenge": "Challenge",
        "js_challenge": "JS Challenge",
        "managed_challenge": "Managed Challenge",
        "log": "Log",
        "skip": "Skip",
        "connectionclose": "Connection Close",
        "whitelist": "Allow",
        "allow": "Allow",
        "add_reporting_directives": "Add Reporting Directives",
        "universal": "Universal",
        "advanced": "Advanced",
        // Zone-setting values (network page showed the raw "on").
        "on": "On",
        "off": "Off",
        "custom": "Custom",
        "standard": "Standard",
        "proxiable": "Proxiable"
    ]
}
