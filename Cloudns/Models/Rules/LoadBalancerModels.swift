import Foundation

struct LoadBalancer: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var name: String?
    var enabled: Bool?
    var ttl: Int?
    var proxied: Bool?
    var defaultPools: [String]?
    var fallbackPool: String?
    var steeringPolicy: String?
    var sessionAffinity: String?
    var sessionAffinityTTL: Double?
    var sessionAffinityAttributes: LBSessionAffinityAttributes?
    /// Region code (WNAM, WEU, …) → ordered pool IDs.
    var regionPools: [String: [String]]?

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, ttl, proxied
        case defaultPools = "default_pools"
        case fallbackPool = "fallback_pool"
        case steeringPolicy = "steering_policy"
        case sessionAffinity = "session_affinity"
        case sessionAffinityTTL = "session_affinity_ttl"
        case sessionAffinityAttributes = "session_affinity_attributes"
        case regionPools = "region_pools"
    }
}

/// Documented `session_affinity_attributes` (all six fields are kept so a PATCH does not drop any).
struct LBSessionAffinityAttributes: Codable, Equatable, Sendable {
    var drainDuration: Double?
    var headers: [String]?
    var requireAllHeaders: Bool?
    var samesite: String?
    var secure: String?
    var zeroDowntimeFailover: String?

    enum CodingKeys: String, CodingKey {
        case headers, samesite, secure
        case drainDuration = "drain_duration"
        case requireAllHeaders = "require_all_headers"
        case zeroDowntimeFailover = "zero_downtime_failover"
    }
}

/// Region codes accepted by `region_pools` (CHINA / ALL_REGIONS are Enterprise-only and not offered).
enum LBRegion {
    static let codes: [(code: String, name: String)] = [
        ("WNAM", "Western North America"), ("ENAM", "Eastern North America"),
        ("WEU", "Western Europe"), ("EEU", "Eastern Europe"),
        ("NSAM", "Northern South America"), ("SSAM", "Southern South America"),
        ("OC", "Oceania"), ("ME", "Middle East"), ("NAF", "North Africa"), ("SAF", "South Africa"),
        ("SAS", "Southern Asia"), ("SEAS", "South East Asia"), ("NEAS", "North East Asia")
    ]

    static func name(_ code: String) -> String {
        guard let name = codes.first(where: { $0.code == code })?.name else { return code }
        // Region names are catalog keys (Localizable.xcstrings); looked up at runtime.
        return Bundle.main.localizedString(forKey: name, value: name, table: nil)
    }
}

/// Pure helpers for the load balancer editor (unit tested).
enum LoadBalancerEditPayload {
    /// Trimmed, non-empty, de-duplicated header names.
    static func cleanHeaders(_ headers: [String]) -> [String] {
        var seen = Set<String>()
        return headers
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Attributes to send: the original ones with headers / require_all_headers replaced when affinity is "header".
    /// `sticky` zero-downtime failover is not supported with header affinity, so it is reset to `temporary`.
    static func attributes(
        original: LBSessionAffinityAttributes?,
        affinity: String,
        headers: [String],
        requireAllHeaders: Bool
    ) -> LBSessionAffinityAttributes? {
        guard affinity == "header" else { return original }
        var attrs = original ?? LBSessionAffinityAttributes()
        attrs.headers = cleanHeaders(headers)
        attrs.requireAllHeaders = requireAllHeaders
        if attrs.zeroDowntimeFailover == "sticky" { attrs.zeroDowntimeFailover = "temporary" }
        return attrs
    }

    /// Drops regions without pools and pools that no longer exist.
    static func regionPools(_ map: [String: [String]], validPoolIds: Set<String>?) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for (region, pools) in map {
            let kept = validPoolIds.map { valid in pools.filter(valid.contains) } ?? pools
            if !kept.isEmpty { out[region] = kept }
        }
        return out
    }

    static func isAffinityValid(affinity: String, headers: [String]) -> Bool {
        affinity != "header" || !cleanHeaders(headers).isEmpty
    }
}

struct LoadBalancerUpdate: Codable, Sendable {
    var name: String?
    var enabled: Bool?
    var ttl: Int?
    var proxied: Bool?
    var defaultPools: [String]?
    var fallbackPool: String?
    var steeringPolicy: String?
    var sessionAffinity: String?
    var sessionAffinityAttributes: LBSessionAffinityAttributes?
    var regionPools: [String: [String]]?

    enum CodingKeys: String, CodingKey {
        case name, enabled, ttl, proxied
        case defaultPools = "default_pools"
        case fallbackPool = "fallback_pool"
        case steeringPolicy = "steering_policy"
        case sessionAffinity = "session_affinity"
        case sessionAffinityAttributes = "session_affinity_attributes"
        case regionPools = "region_pools"
    }
}

typealias LoadBalancerInput = LoadBalancerUpdate

struct LBPool: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var name: String?
    var enabled: Bool?
    var description: String?
    var minOrigins: Int?
    var monitor: String?
    var origins: [LBOrigin]?

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, description, monitor, origins
        case minOrigins = "minimum_origins"
    }
}

struct LBOrigin: Codable, Identifiable, Equatable, Sendable {
    let id: String?
    var name: String?
    var address: String?
    var enabled: Bool?
    var weight: Double?
    /// Kept so a PATCH round-trip does not drop a Host header override or custom port.
    var header: [String: [String]]?
    var port: Int?

    var idResolved: String { id ?? name ?? UUID().uuidString }
}

struct LBMonitor: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var type: String?
    var description: String?
    var method: String?
    var path: String?
    var header: [String: [String]]?
    var port: Int?
    var retries: Int?
    var timeout: Int?
    var interval: Int?
    var expectedBody: String?
    var expectedCodes: String?

    enum CodingKeys: String, CodingKey {
        case id, type, description, method, path, header, port, retries, timeout, interval
        case expectedBody = "expected_body"
        case expectedCodes = "expected_codes"
    }
}

struct LBPoolUpdate: Codable, Sendable {
    var name: String
    var description: String?
    var enabled: Bool
    var minimumOrigins: Int?
    var monitor: String?
    var origins: [LBOrigin]

    enum CodingKeys: String, CodingKey {
        case name, description, enabled, monitor, origins
        case minimumOrigins = "minimum_origins"
    }
}

struct LBMonitorUpdate: Codable, Sendable {
    var type: String
    var description: String?
    var method: String?
    var path: String?
    var port: Int?
    var retries: Int?
    var timeout: Int?
    var interval: Int?
    var expectedCodes: String?

    enum CodingKeys: String, CodingKey {
        case type, description, method, path, port, retries, timeout, interval
        case expectedCodes = "expected_codes"
    }
}

// MARK: - Edit drafts (Phase 3b)

/// Editable origin row used by the pool editor.
struct LBOriginDraft: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var address: String
    var weight: Double
    var enabled: Bool
    var header: [String: [String]]?
    var port: Int?

    init(id: UUID = UUID(), name: String = "", address: String = "", weight: Double = 1, enabled: Bool = true, header: [String: [String]]? = nil, port: Int? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.weight = weight
        self.enabled = enabled
        self.header = header
        self.port = port
    }

    init(origin: LBOrigin) {
        self.init(
            name: origin.name ?? "",
            address: origin.address ?? "",
            weight: origin.weight ?? 1,
            enabled: origin.enabled ?? true,
            header: origin.header,
            port: origin.port
        )
    }
}

enum LBEditValidation {
    /// Official docs: pool name allows only alphanumerics, hyphens and underscores.
    static func isValidPoolName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        return trimmed.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }
    }

    /// Builds origins for a pool PATCH; drops blank rows, clamps weight to the documented 0...1 range.
    static func origins(from drafts: [LBOriginDraft]) -> [LBOrigin] {
        drafts.compactMap { draft in
            let address = draft.address.trimmingCharacters(in: .whitespaces)
            guard !address.isEmpty else { return nil }
            let name = draft.name.trimmingCharacters(in: .whitespaces)
            return LBOrigin(
                id: nil,
                name: name.isEmpty ? address : name,
                address: address,
                enabled: draft.enabled,
                weight: min(max(draft.weight, 0), 1),
                header: draft.header,
                port: draft.port
            )
        }
    }

    /// Monitor types that carry an HTTP path / expected codes.
    static func isHTTPMonitor(_ type: String) -> Bool {
        type == "http" || type == "https"
    }

    /// Monitor types for which the docs say a port is required.
    static func monitorRequiresPort(_ type: String) -> Bool {
        type == "tcp" || type == "udp_icmp" || type == "smtp"
    }
}
