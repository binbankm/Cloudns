import Foundation

struct DNSRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let type: String
    let name: String
    let content: String?
    let proxiable: Bool?
    var proxied: Bool?
    let ttl: Int
    let locked: Bool?
    let zoneId: String?
    let zoneName: String?
    let modifiedOn: String?
    let createdOn: String?
    let priority: Int?
    let comment: String?
    let tags: [String]?
    let data: DNSRecordData?

    init(
        id: String,
        type: String,
        name: String,
        content: String?,
        proxiable: Bool? = nil,
        proxied: Bool? = nil,
        ttl: Int = 1,
        locked: Bool? = nil,
        zoneId: String? = nil,
        zoneName: String? = nil,
        modifiedOn: String? = nil,
        createdOn: String? = nil,
        priority: Int? = nil,
        comment: String? = nil,
        tags: [String]? = nil,
        data: DNSRecordData? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.content = content
        self.proxiable = proxiable
        self.proxied = proxied
        self.ttl = ttl
        self.locked = locked
        self.zoneId = zoneId
        self.zoneName = zoneName
        self.modifiedOn = modifiedOn
        self.createdOn = createdOn
        self.priority = priority
        self.comment = comment
        self.tags = tags
        self.data = data
    }

    enum CodingKeys: String, CodingKey {
        case id, type, name, content, proxiable, proxied, ttl, locked, priority, comment, tags, data
        case zoneId = "zone_id"
        case zoneName = "zone_name"
        case modifiedOn = "modified_on"
        case createdOn = "created_on"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.type = try container.decodeIfPresent(String.self, forKey: .type) ?? "A"
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.content = try container.decodeIfPresent(String.self, forKey: .content)
        self.proxiable = try container.decodeIfPresent(Bool.self, forKey: .proxiable)
        self.proxied = try container.decodeIfPresent(Bool.self, forKey: .proxied)
        self.ttl = try container.decodeIfPresent(Int.self, forKey: .ttl) ?? 1
        self.locked = try container.decodeIfPresent(Bool.self, forKey: .locked)
        self.zoneId = try container.decodeIfPresent(String.self, forKey: .zoneId)
        self.zoneName = try container.decodeIfPresent(String.self, forKey: .zoneName)
        self.modifiedOn = try container.decodeIfPresent(String.self, forKey: .modifiedOn)
        self.createdOn = try container.decodeIfPresent(String.self, forKey: .createdOn)
        self.priority = try container.decodeIfPresent(Int.self, forKey: .priority)
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment)
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags)
        self.data = try container.decodeIfPresent(DNSRecordData.self, forKey: .data)
    }
}

/// Structured components of a DNS record (the `data` object of the Cloudflare DNS Records API).
/// Field names follow https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/edit/
struct DNSRecordData: Codable, Equatable, Sendable {
    // SRV
    var service: String?
    var proto: String?
    var name: String?
    var priority: Int?
    var weight: Int?
    var port: Int?
    var target: String?

    // CAA (`flags` is numeric) / NAPTR (`flags` is a string, kept in `textFlags`)
    var flags: Int?
    var textFlags: String?
    var tag: String?
    var value: String?

    // TLSA / SMIMEA
    var usage: Int?
    var selector: Int?
    var matchingType: Int?
    var certificate: String?

    // SSHFP / DS / CERT / DNSKEY
    var algorithm: Int?
    /// SSHFP fingerprint type or CERT certificate type (both sent as `type`).
    var subtype: Int?
    var fingerprint: String?
    var keyTag: Int?
    var digest: String?
    var digestType: Int?
    var protocolNumber: Int?
    var publicKey: String?

    // NAPTR
    var order: Int?
    var preference: Int?
    var regex: String?
    var replacement: String?

    enum CodingKeys: String, CodingKey {
        case service, proto, name, priority, weight, port, target
        case flags, tag, value
        case usage, selector, certificate, algorithm, fingerprint, digest
        case matchingType = "matching_type"
        case subtype = "type"
        case keyTag = "key_tag"
        case digestType = "digest_type"
        case protocolNumber = "protocol"
        case publicKey = "public_key"
        case order, preference, regex, replacement
    }

    init(
        service: String? = nil, proto: String? = nil, name: String? = nil,
        priority: Int? = nil, weight: Int? = nil, port: Int? = nil, target: String? = nil,
        flags: Int? = nil, textFlags: String? = nil, tag: String? = nil, value: String? = nil,
        usage: Int? = nil, selector: Int? = nil, matchingType: Int? = nil, certificate: String? = nil,
        algorithm: Int? = nil, subtype: Int? = nil, fingerprint: String? = nil,
        keyTag: Int? = nil, digest: String? = nil, digestType: Int? = nil,
        protocolNumber: Int? = nil, publicKey: String? = nil,
        order: Int? = nil, preference: Int? = nil, regex: String? = nil, replacement: String? = nil
    ) {
        self.service = service
        self.proto = proto
        self.name = name
        self.priority = priority
        self.weight = weight
        self.port = port
        self.target = target
        self.flags = flags
        self.textFlags = textFlags
        self.tag = tag
        self.value = value
        self.usage = usage
        self.selector = selector
        self.matchingType = matchingType
        self.certificate = certificate
        self.algorithm = algorithm
        self.subtype = subtype
        self.fingerprint = fingerprint
        self.keyTag = keyTag
        self.digest = digest
        self.digestType = digestType
        self.protocolNumber = protocolNumber
        self.publicKey = publicKey
        self.order = order
        self.preference = preference
        self.regex = regex
        self.replacement = replacement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        service = try? c.decodeIfPresent(String.self, forKey: .service)
        proto = try? c.decodeIfPresent(String.self, forKey: .proto)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        priority = Self.lenientInt(c, .priority)
        weight = Self.lenientInt(c, .weight)
        port = Self.lenientInt(c, .port)
        target = try? c.decodeIfPresent(String.self, forKey: .target)
        // CAA returns numeric flags; NAPTR returns string flags. Accept both without failing the record.
        if let number = try? c.decodeIfPresent(Int.self, forKey: .flags) {
            flags = number
        } else {
            textFlags = try? c.decodeIfPresent(String.self, forKey: .flags)
        }
        tag = try? c.decodeIfPresent(String.self, forKey: .tag)
        value = try? c.decodeIfPresent(String.self, forKey: .value)
        usage = Self.lenientInt(c, .usage)
        selector = Self.lenientInt(c, .selector)
        matchingType = Self.lenientInt(c, .matchingType)
        certificate = try? c.decodeIfPresent(String.self, forKey: .certificate)
        algorithm = Self.lenientInt(c, .algorithm)
        subtype = Self.lenientInt(c, .subtype)
        fingerprint = try? c.decodeIfPresent(String.self, forKey: .fingerprint)
        keyTag = Self.lenientInt(c, .keyTag)
        digest = try? c.decodeIfPresent(String.self, forKey: .digest)
        digestType = Self.lenientInt(c, .digestType)
        protocolNumber = Self.lenientInt(c, .protocolNumber)
        publicKey = try? c.decodeIfPresent(String.self, forKey: .publicKey)
        order = Self.lenientInt(c, .order)
        preference = Self.lenientInt(c, .preference)
        regex = try? c.decodeIfPresent(String.self, forKey: .regex)
        replacement = try? c.decodeIfPresent(String.self, forKey: .replacement)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(service, forKey: .service)
        try c.encodeIfPresent(proto, forKey: .proto)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(priority, forKey: .priority)
        try c.encodeIfPresent(weight, forKey: .weight)
        try c.encodeIfPresent(port, forKey: .port)
        try c.encodeIfPresent(target, forKey: .target)
        if let textFlags {
            try c.encode(textFlags, forKey: .flags)
        } else {
            try c.encodeIfPresent(flags, forKey: .flags)
        }
        try c.encodeIfPresent(tag, forKey: .tag)
        try c.encodeIfPresent(value, forKey: .value)
        try c.encodeIfPresent(usage, forKey: .usage)
        try c.encodeIfPresent(selector, forKey: .selector)
        try c.encodeIfPresent(matchingType, forKey: .matchingType)
        try c.encodeIfPresent(certificate, forKey: .certificate)
        try c.encodeIfPresent(algorithm, forKey: .algorithm)
        try c.encodeIfPresent(subtype, forKey: .subtype)
        try c.encodeIfPresent(fingerprint, forKey: .fingerprint)
        try c.encodeIfPresent(keyTag, forKey: .keyTag)
        try c.encodeIfPresent(digest, forKey: .digest)
        try c.encodeIfPresent(digestType, forKey: .digestType)
        try c.encodeIfPresent(protocolNumber, forKey: .protocolNumber)
        try c.encodeIfPresent(publicKey, forKey: .publicKey)
        try c.encodeIfPresent(order, forKey: .order)
        try c.encodeIfPresent(preference, forKey: .preference)
        try c.encodeIfPresent(regex, forKey: .regex)
        try c.encodeIfPresent(replacement, forKey: .replacement)
    }

    /// Cloudflare documents these as numbers; tolerate whole-number doubles so one odd value cannot break the record list.
    private static func lenientInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.rounded() == value, abs(value) <= 1_000_000_000 { return Int(value) }
        return nil
    }
}

struct DNSRecordPayload: Codable, Sendable {
    let type: String
    let name: String
    let content: String?
    let ttl: Int
    let proxied: Bool?
    let priority: Int?
    let comment: String?
    let tags: [String]?
    let data: DNSRecordData?

    init(
        type: String,
        name: String,
        content: String?,
        ttl: Int = 1,
        proxied: Bool? = nil,
        priority: Int? = nil,
        comment: String? = nil,
        tags: [String]? = nil,
        data: DNSRecordData? = nil
    ) {
        self.type = type
        self.name = name
        self.content = content
        self.ttl = ttl
        self.proxied = proxied
        self.priority = priority
        self.comment = comment
        self.tags = tags
        self.data = data
    }
}
