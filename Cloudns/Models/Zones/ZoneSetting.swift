import Foundation

// API field names are snake_case; properties mirror them for Codable round-trips.

struct SecurityHeader: Codable, Equatable, Sendable {
    struct StrictTransportSecurity: Codable, Equatable, Sendable {
        var enabled: Bool
        var max_age: Int // swiftlint:disable:this identifier_name
        var include_subdomains: Bool // swiftlint:disable:this identifier_name
        var nosniff: Bool
        var preload: Bool?
    }

    var strict_transport_security: StrictTransportSecurity
}

extension SecurityHeader.StrictTransportSecurity {
    // The API omits fields it considers defaulted; requiring every field made
    // the whole security_header value undecodable (shown as defaults).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        max_age = try container.decodeIfPresent(Int.self, forKey: .max_age) ?? 0
        include_subdomains = try container.decodeIfPresent(Bool.self, forKey: .include_subdomains) ?? false
        nosniff = try container.decodeIfPresent(Bool.self, forKey: .nosniff) ?? false
        preload = try container.decodeIfPresent(Bool.self, forKey: .preload)
    }

    enum CodingKeys: String, CodingKey {
        case enabled, max_age, include_subdomains, nosniff, preload // swiftlint:disable:this identifier_name
    }
}

enum SettingValue: Codable, Equatable {
    case string(String)
    case int(Int)
    case bool(Bool)
    case object([String: String])
    case securityHeader(SecurityHeader)
    /// Doubles, arrays and nested objects (e.g. `mobile_redirect`), kept verbatim
    /// so a round-trip never rewrites them as an empty/invalid value.
    case json(JSONValue)
    case null
    case unknown

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let intVal = try? container.decode(Int.self) {
            self = .int(intVal)
        } else if let boolVal = try? container.decode(Bool.self) {
            self = .bool(boolVal)
        } else if let stringVal = try? container.decode(String.self) {
            self = .string(stringVal)
        } else if let securityHeader = try? container.decode(SecurityHeader.self) {
            self = .securityHeader(securityHeader)
        } else if let objVal = try? container.decode([String: String].self) {
            self = .object(objVal)
        } else if let jsonVal = try? container.decode(JSONValue.self) {
            self = .json(jsonVal)
        } else {
            self = .unknown
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let val): try container.encode(val)
        case .int(let val): try container.encode(val)
        case .bool(let val): try container.encode(val)
        case .object(let val): try container.encode(val)
        case .securityHeader(let val): try container.encode(val)
        case .json(let val): try container.encode(val)
        case .null: try container.encodeNil()
        // Writing nothing produced a missing `value` field; null is explicit.
        case .unknown: try container.encodeNil()
        }
    }

    var stringValue: String? {
        switch self {
        case .string(let val): return val
        case .bool(let val): return val ? "on" : "off"
        case .int(let val): return String(val)
        case .json(let val): return val.stringValue ?? val.displayText
        default: return nil
        }
    }

    var boolValue: Bool {
        switch self {
        case .bool(let val): return val
        case .string(let val): return val.lowercased() == "on" || val.lowercased() == "true"
        case .int(let val): return val == 1
        default: return false
        }
    }

    var intValue: Int? {
        switch self {
        case .int(let val): return val
        case .string(let val): return Int(val)
        case .json(let val): return val.intValue
        default: return nil
        }
    }

    var objectValue: [String: String]? {
        if case .object(let val) = self { return val }
        return nil
    }

    var securityHeaderValue: SecurityHeader? {
        if case .securityHeader(let val) = self { return val }
        return nil
    }
}

struct ZoneSetting: Codable, Identifiable, Sendable {
    /// Stable identity: a fresh UUID per access made SwiftUI treat every
    /// render as a different row when the API omitted `id`.
    var id: String { rawId ?? fallbackId }
    let rawId: String?
    private let fallbackId: String
    let value: SettingValue
    let editable: Bool?
    let modified_on: String?

    init(id: String? = nil, value: SettingValue, editable: Bool? = nil, modified_on: String? = nil) {
        self.rawId = id
        self.fallbackId = UUID().uuidString
        self.value = value
        self.editable = editable
        self.modified_on = modified_on
    }

    enum CodingKeys: String, CodingKey {
        case rawId = "id"
        case value
        case editable
        case modified_on
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rawId = try container.decodeIfPresent(String.self, forKey: .rawId)
        fallbackId = UUID().uuidString
        value = try container.decode(SettingValue.self, forKey: .value)
        editable = try container.decodeIfPresent(Bool.self, forKey: .editable)
        modified_on = try container.decodeIfPresent(String.self, forKey: .modified_on)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(rawId, forKey: .rawId)
        try container.encode(value, forKey: .value)
        try container.encodeIfPresent(editable, forKey: .editable)
        try container.encodeIfPresent(modified_on, forKey: .modified_on)
    }
}

// MARK: - Bot Management Config

public struct BotManagementConfig: Codable, Sendable {
    public let fight_mode: Bool?
    public let optimize_wordpress: Bool?
    public let sbfm_definitely_automated: String?
    public let sbfm_likely_automated: String?
    public let sbfm_verified_bots: String?
    public let sbfm_static_resource_protection: Bool? // swiftlint:disable:this identifier_name
    public let enable_js: Bool? // swiftlint:disable:this identifier_name
    public let ai_bots_protection: String? // swiftlint:disable:this identifier_name
    public let crawler_protection: String? // swiftlint:disable:this identifier_name
    public let is_robots_txt_managed: Bool? // swiftlint:disable:this identifier_name
    public let cf_robots_variant: String? // swiftlint:disable:this identifier_name

    public init(
        fight_mode: Bool? = nil,
        optimize_wordpress: Bool? = nil,
        sbfm_definitely_automated: String? = nil,
        sbfm_likely_automated: String? = nil,
        sbfm_verified_bots: String? = nil,
        sbfm_static_resource_protection: Bool? = nil, // swiftlint:disable:this identifier_name
        enable_js: Bool? = nil, // swiftlint:disable:this identifier_name
        ai_bots_protection: String? = nil, // swiftlint:disable:this identifier_name
        crawler_protection: String? = nil, // swiftlint:disable:this identifier_name
        is_robots_txt_managed: Bool? = nil, // swiftlint:disable:this identifier_name
        cf_robots_variant: String? = nil // swiftlint:disable:this identifier_name
    ) {
        self.fight_mode = fight_mode
        self.optimize_wordpress = optimize_wordpress
        self.sbfm_definitely_automated = sbfm_definitely_automated
        self.sbfm_likely_automated = sbfm_likely_automated
        self.sbfm_verified_bots = sbfm_verified_bots
        self.sbfm_static_resource_protection = sbfm_static_resource_protection
        self.enable_js = enable_js
        self.ai_bots_protection = ai_bots_protection
        self.crawler_protection = crawler_protection
        self.is_robots_txt_managed = is_robots_txt_managed
        self.cf_robots_variant = cf_robots_variant
    }
}
