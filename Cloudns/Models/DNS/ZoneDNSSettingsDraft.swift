import Foundation

// MARK: - Zone DNS settings (Phase 3b)

// GET / PATCH zones/{zone_id}/dns_settings
// developers.cloudflare.com/api/resources/dns/subresources/settings/subresources/zone/methods/edit
// Ranges below are copied from the API reference (checked 2026-12-24):
//   ns_ttl 30–86400, soa.expire 86400–2419200, soa.min_ttl 60–86400,
//   soa.refresh 600–86400, soa.retry 600–86400, soa.ttl 300–86400.
// The PATCH body only carries fields that changed, so settings the editor does not own
// (nameservers, internal_dns, secondary_overrides, zone_mode) are never rewritten.

struct ZoneDNSSettingsDraft: Equatable, Sendable {
    var flattenAllCNAMEs: Bool
    var multiProvider: Bool
    var nsTTL: Int
    var soaExpire: Int
    var soaMinTTL: Int
    var soaRefresh: Int
    var soaRetry: Int
    var soaTTL: Int
    var soaMName: String
    var soaRName: String

    // Read-only context shown to the user.
    let zoneMode: String?
    let nameserverType: String?
    let secondaryOverrides: Bool?

    static let nsTTLRange = 30 ... 86_400
    static let expireRange = 86_400 ... 2_419_200
    static let minTTLRange = 60 ... 86_400
    static let refreshRange = 600 ... 86_400
    static let retryRange = 600 ... 86_400
    static let soaTTLRange = 300 ... 86_400

    init(json: JSONValue) {
        let soa = json["soa"]
        flattenAllCNAMEs = json["flatten_all_cnames"]?.boolValue ?? false
        multiProvider = json["multi_provider"]?.boolValue ?? false
        nsTTL = json["ns_ttl"]?.intValue ?? 86_400
        soaExpire = soa?["expire"]?.intValue ?? 604_800
        soaMinTTL = soa?["min_ttl"]?.intValue ?? 1800
        soaRefresh = soa?["refresh"]?.intValue ?? 10_000
        soaRetry = soa?["retry"]?.intValue ?? 2400
        soaTTL = soa?["ttl"]?.intValue ?? 3600
        soaMName = soa?["mname"]?.stringValue ?? ""
        soaRName = soa?["rname"]?.stringValue ?? ""
        zoneMode = json["zone_mode"]?.stringValue
        nameserverType = json["nameservers"]?["type"]?.stringValue
        secondaryOverrides = json["secondary_overrides"]?.boolValue
    }

    /// Localized description of the first out-of-range value, or nil when valid.
    var validationError: String? {
        let checks: [(Int, ClosedRange<Int>, String)] = [
            (nsTTL, Self.nsTTLRange, "NS TTL"),
            (soaExpire, Self.expireRange, "SOA Expire"),
            (soaMinTTL, Self.minTTLRange, "SOA Minimum TTL"),
            (soaRefresh, Self.refreshRange, "SOA Refresh"),
            (soaRetry, Self.retryRange, "SOA Retry"),
            (soaTTL, Self.soaTTLRange, "SOA TTL")
        ]
        for (value, range, name) in checks where !range.contains(value) {
            return String(localized: "\(name) must be between \(range.lowerBound) and \(range.upperBound) seconds")
        }
        return nil
    }

    /// PATCH body containing only the fields that differ from `original`. nil when nothing changed.
    func patchBody(comparedTo original: ZoneDNSSettingsDraft) -> JSONValue? {
        var body: [String: JSONValue] = [:]
        if flattenAllCNAMEs != original.flattenAllCNAMEs { body["flatten_all_cnames"] = .bool(flattenAllCNAMEs) }
        if multiProvider != original.multiProvider { body["multi_provider"] = .bool(multiProvider) }
        if nsTTL != original.nsTTL { body["ns_ttl"] = .number(Double(nsTTL)) }

        var soa: [String: JSONValue] = [:]
        if soaExpire != original.soaExpire { soa["expire"] = .number(Double(soaExpire)) }
        if soaMinTTL != original.soaMinTTL { soa["min_ttl"] = .number(Double(soaMinTTL)) }
        if soaRefresh != original.soaRefresh { soa["refresh"] = .number(Double(soaRefresh)) }
        if soaRetry != original.soaRetry { soa["retry"] = .number(Double(soaRetry)) }
        if soaTTL != original.soaTTL { soa["ttl"] = .number(Double(soaTTL)) }
        let mname = soaMName.trimmingCharacters(in: .whitespaces)
        if mname != original.soaMName {
            // API: "If null, a Cloudflare-assigned value will be used."
            soa["mname"] = mname.isEmpty ? .null : .string(mname)
        }
        let rname = soaRName.trimmingCharacters(in: .whitespaces)
        if rname != original.soaRName, !rname.isEmpty { soa["rname"] = .string(rname) }
        if !soa.isEmpty { body["soa"] = .object(soa) }

        return body.isEmpty ? nil : .object(body)
    }
}
