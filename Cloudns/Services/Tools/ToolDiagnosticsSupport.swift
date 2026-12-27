import Foundation

// MARK: - Shared diagnostics plumbing

/// The one ephemeral session configuration every tool uses: no cache, no cookies, short timeouts,
/// so a probe always measures the network as it is right now.
enum DiagnosticSession {
    static func make(delegate: URLSessionDelegate? = nil) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 6
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    /// The shared session for tools that need no delegate callbacks.
    static let shared = make()
}

/// Turning what the user typed (a bare host, a URL with scheme/path/port) into the host or URL a
/// probe actually needs. One implementation, so every tool accepts the same input shapes.
enum DiagnosticInput {
    /// `https://Example.com:8443/path?q=1` → `example.com`. Returns "" when the input
    /// has no usable host part, so callers fail honestly instead of probing (or
    /// copying into a shell command) whatever was typed.
    static func host(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var host = URLComponents(string: withScheme)?.host, !host.isEmpty else {
            return ""
        }
        host = host.lowercased()
        // A trailing dot is the same host; keeping it breaks SNI/hostname matching
        // and RDAP lookups, so the canonical form drops it.
        if host.hasSuffix(".") {
            host.removeLast()
        }
        return isPlausibleHost(host) ? host : ""
    }

    /// Hostname labels (underscore and wildcard labels included, for DNS queries) or
    /// an IP literal. Anything with spaces, shell or URL punctuation is rejected.
    private static func isPlausibleHost(_ host: String) -> Bool {
        if host.contains(":") {
            // IPv6 literal, as URLComponents reports it (no brackets).
            return CIDRMatcher.addressBytes(host)?.count == 16
        }
        guard host.count <= 253 else { return false }
        let labelCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_*"))
        return host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            !label.isEmpty && label.count <= 63
                && label.unicodeScalars.allSatisfy { labelCharacters.contains($0) }
                && !label.hasPrefix("-") && !label.hasSuffix("-")
        }
    }

    /// Host plus explicit port when the user typed one (`example.com:8443`), for TLS inspection.
    static func hostAndPort(from input: String) -> (host: String, port: Int?) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        let components = URLComponents(string: withScheme)
        return (host(from: input), components?.port)
    }

    /// A probe URL: bare hosts get `https://`, an explicit scheme/path is kept as typed.
    static func url(from input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: withScheme), let host = url.host, !host.isEmpty,
              isPlausibleHost(host.lowercased()),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

// MARK: - Public resolvers

/// A public DNS-over-HTTPS resolver. The benchmark and the propagation check ask the same six
/// resolvers; they are anycast services, so no city is claimed for an answer.
struct PublicResolver: Sendable {
    /// How the endpoint is queried. Only some providers offer the JSON convenience
    /// API; Quad9, OpenDNS and DNSPod speak RFC 8484 wire format only, and a JSON
    /// GET to them fails every time.
    enum Format: Sendable {
        case json
        case wire
    }

    let name: String
    let ip: String
    let endpoint: String
    let format: Format

    var endpointHost: String {
        URLComponents(string: endpoint)?.host ?? endpoint
    }

    static let all: [PublicResolver] = [
        PublicResolver(name: "Cloudflare", ip: "1.1.1.1", endpoint: "https://1.1.1.1/dns-query", format: .json),
        PublicResolver(name: "Google Public", ip: "8.8.8.8", endpoint: "https://dns.google/resolve", format: .json),
        PublicResolver(name: "Quad9", ip: "9.9.9.9", endpoint: "https://dns.quad9.net/dns-query", format: .wire),
        PublicResolver(name: "OpenDNS", ip: "208.67.222.222", endpoint: "https://doh.opendns.com/dns-query", format: .wire),
        PublicResolver(name: "AliDNS", ip: "223.5.5.5", endpoint: "https://dns.alidns.com/resolve", format: .json),
        PublicResolver(name: "DNSPod", ip: "119.29.29.29", endpoint: "https://doh.pub/dns-query", format: .wire)
    ]
}

// MARK: - DNS-over-HTTPS (JSON) query

/// One answer record from a DoH JSON response.
struct DoHAnswer: Decodable, Sendable {
    let name: String
    let type: Int
    let ttl: Int
    let data: String

    enum CodingKeys: String, CodingKey {
        case name
        case type
        case ttl = "TTL"
        case data
    }
}

/// The parts of a DoH JSON response the tools use.
struct DoHResponse: Decodable, Sendable {
    /// DNS response code (0 = NOERROR, 3 = NXDOMAIN, …).
    let status: Int
    /// Authenticated-data flag: the resolver validated DNSSEC for this answer.
    let authenticatedData: Bool?
    let answers: [DoHAnswer]?

    enum CodingKeys: String, CodingKey {
        case status = "Status"
        case authenticatedData = "AD"
        case answers = "Answer"
    }
}

enum DoHClient {
    /// Queries one resolver and measures the round trip. Throws on transport/HTTP/decode failure;
    /// a DNS-level failure (NXDOMAIN etc.) is returned as `status`, not thrown.
    static func query(
        endpoint: String,
        name: String,
        type: String,
        dnssec: Bool = false
    ) async throws -> (response: DoHResponse, latencyMs: Double) {
        guard var components = URLComponents(string: endpoint) else {
            throw APIError.invalidURL
        }
        var queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "type", value: type)
        ]
        if dnssec {
            queryItems.append(URLQueryItem(name: "do", value: "true"))
        }
        components.queryItems = queryItems
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.setValue("application/dns-json", forHTTPHeaderField: "Accept")

        let start = CFAbsoluteTimeGetCurrent()
        let (data, response) = try await DiagnosticSession.shared.data(for: request)
        let latencyMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw APIError.cloudflareError("DNS Lookup request failed")
        }
        return (try JSONDecoder().decode(DoHResponse.self, from: data), latencyMs)
    }

    /// Queries one catalog resolver in the format its endpoint actually speaks.
    static func query(
        resolver: PublicResolver,
        name: String,
        type: String
    ) async throws -> (response: DoHResponse, latencyMs: Double) {
        switch resolver.format {
        case .json:
            return try await query(endpoint: resolver.endpoint, name: name, type: type)
        case .wire:
            return try await wireQuery(endpoint: resolver.endpoint, name: name, type: type)
        }
    }

    // MARK: - RFC 8484 wire format

    /// Wire-format query (`GET ?dns=<base64url>`) for resolvers without a JSON API.
    private static func wireQuery(
        endpoint: String,
        name: String,
        type: String
    ) async throws -> (response: DoHResponse, latencyMs: Double) {
        guard let message = wireMessage(name: name, type: type),
              var components = URLComponents(string: endpoint) else {
            throw APIError.invalidURL
        }
        let encoded = message.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        components.queryItems = [URLQueryItem(name: "dns", value: encoded)]
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.setValue("application/dns-message", forHTTPHeaderField: "Accept")

        let start = CFAbsoluteTimeGetCurrent()
        let (data, response) = try await DiagnosticSession.shared.data(for: request)
        let latencyMs = (CFAbsoluteTimeGetCurrent() - start) * 1000
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let parsed = parseWireResponse([UInt8](data)) else {
            throw APIError.cloudflareError("DNS Lookup request failed")
        }
        return (parsed, latencyMs)
    }

    /// One-question DNS message: ID 0 (RFC 8484 cache friendliness), RD set, IN class.
    private static func wireMessage(name: String, type: String) -> Data? {
        guard let typeNumber = typeNumber(type) else { return nil }
        var bytes: [UInt8] = [0, 0, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]
        let trimmed = name.hasSuffix(".") ? String(name.dropLast()) : name
        guard !trimmed.isEmpty else { return nil }
        for label in trimmed.split(separator: ".", omittingEmptySubsequences: false) {
            let labelBytes = [UInt8](label.utf8)
            // Wire labels are ASCII (punycode for IDN); a unicode label would be
            // queried as a different name than the JSON resolvers were asked about.
            guard !labelBytes.isEmpty, labelBytes.count <= 63,
                  labelBytes.allSatisfy({ $0 < 0x80 }) else { return nil }
            bytes.append(UInt8(labelBytes.count))
            bytes.append(contentsOf: labelBytes)
        }
        bytes.append(0)
        bytes.append(UInt8(typeNumber >> 8))
        bytes.append(UInt8(typeNumber & 0xFF))
        bytes.append(contentsOf: [0, 1])
        return Data(bytes)
    }

    /// Parses a wire response into the same shape the JSON API returns.
    private static func parseWireResponse(_ bytes: [UInt8]) -> DoHResponse? {
        guard bytes.count >= 12 else { return nil }
        func uint16(_ offset: Int) -> Int {
            (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
        }
        let flags = uint16(2)
        let questionCount = uint16(4)
        let answerCount = uint16(6)
        var offset = 12
        for _ in 0 ..< questionCount {
            guard let next = skipName(bytes, offset: offset), next + 4 <= bytes.count else {
                return nil
            }
            offset = next + 4
        }
        var answers: [DoHAnswer] = []
        for _ in 0 ..< answerCount {
            guard let nameEnd = skipName(bytes, offset: offset),
                  nameEnd + 10 <= bytes.count,
                  let owner = readName(bytes, offset: offset) else { return nil }
            let recordType = uint16(nameEnd)
            let ttl = (uint16(nameEnd + 4) << 16) | uint16(nameEnd + 6)
            let dataLength = uint16(nameEnd + 8)
            let dataStart = nameEnd + 10
            guard dataStart + dataLength <= bytes.count else { return nil }
            answers.append(DoHAnswer(
                name: owner,
                type: recordType,
                ttl: ttl,
                data: formatRDATA(bytes, start: dataStart, length: dataLength, type: recordType)
            ))
            offset = dataStart + dataLength
        }
        return DoHResponse(
            status: flags & 0x000F,
            authenticatedData: flags & 0x0020 != 0,
            answers: answers
        )
    }

    /// Offset just past the (possibly compressed) name at `offset`, or nil if malformed.
    private static func skipName(_ bytes: [UInt8], offset: Int) -> Int? {
        var cursor = offset
        while cursor < bytes.count {
            let length = Int(bytes[cursor])
            if length == 0 {
                return cursor + 1
            }
            if length & 0xC0 == 0xC0 {
                return cursor + 2 <= bytes.count ? cursor + 2 : nil
            }
            guard length & 0xC0 == 0 else { return nil }
            cursor += 1 + length
        }
        return nil
    }

    /// Dotted name with trailing dot (the JSON API's shape), following compression
    /// pointers with a jump cap so a pointer loop cannot spin.
    private static func readName(_ bytes: [UInt8], offset: Int) -> String? {
        var labels: [String] = []
        var cursor = offset
        var jumps = 0
        while cursor < bytes.count {
            let length = Int(bytes[cursor])
            if length == 0 {
                return labels.isEmpty ? "." : labels.joined(separator: ".") + "."
            }
            if length & 0xC0 == 0xC0 {
                guard cursor + 2 <= bytes.count, jumps < 16 else { return nil }
                cursor = ((length & 0x3F) << 8) | Int(bytes[cursor + 1])
                jumps += 1
                continue
            }
            guard length & 0xC0 == 0, cursor + 1 + length <= bytes.count else { return nil }
            let label = bytes[(cursor + 1) ..< (cursor + 1 + length)]
            labels.append(String(bytes: label, encoding: .utf8) ?? "")
            cursor += 1 + length
        }
        return nil
    }

    /// Presentation form of one record's data, matching what the JSON API returns
    /// for the types the tools query; anything else is shown as hex, not guessed.
    private static func formatRDATA(_ bytes: [UInt8], start: Int, length: Int, type: Int) -> String {
        let end = start + length
        func uint16(_ offset: Int) -> Int? {
            offset + 2 <= end ? (Int(bytes[offset]) << 8) | Int(bytes[offset + 1]) : nil
        }
        func uint32(_ offset: Int) -> Int? {
            guard let high = uint16(offset), let low = uint16(offset + 2) else { return nil }
            return (high << 16) | low
        }
        switch type {
        case 1 where length == 4:
            return bytes[start ..< end].map(String.init).joined(separator: ".")
        case 28 where length == 16:
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            var address = in6_addr()
            withUnsafeMutableBytes(of: &address) { raw in
                raw.copyBytes(from: Array(bytes[start ..< end]))
            }
            if inet_ntop(AF_INET6, &address, &buffer, socklen_t(buffer.count)) != nil {
                return String(cString: buffer)
            }
        case 2, 5, 12:
            if let name = readName(bytes, offset: start) { return name }
        case 15:
            if let preference = uint16(start), let name = readName(bytes, offset: start + 2) {
                return "\(preference) \(name)"
            }
        case 16:
            var strings: [String] = []
            var cursor = start
            while cursor < end {
                let stringLength = Int(bytes[cursor])
                guard cursor + 1 + stringLength <= end else { break }
                let chunk = bytes[(cursor + 1) ..< (cursor + 1 + stringLength)]
                strings.append("\"\(String(bytes: chunk, encoding: .utf8) ?? "")\"")
                cursor += 1 + stringLength
            }
            if !strings.isEmpty { return strings.joined(separator: " ") }
        case 6:
            if let primary = readName(bytes, offset: start),
               let primaryEnd = skipName(bytes, offset: start),
               let responsible = readName(bytes, offset: primaryEnd),
               let responsibleEnd = skipName(bytes, offset: primaryEnd),
               let serial = uint32(responsibleEnd),
               let refresh = uint32(responsibleEnd + 4),
               let retry = uint32(responsibleEnd + 8),
               let expire = uint32(responsibleEnd + 12),
               let minimum = uint32(responsibleEnd + 16) {
                return "\(primary) \(responsible) \(serial) \(refresh) \(retry) \(expire) \(minimum)"
            }
        case 33:
            if let priority = uint16(start), let weight = uint16(start + 2),
               let port = uint16(start + 4), let target = readName(bytes, offset: start + 6) {
                return "\(priority) \(weight) \(port) \(target)"
            }
        case 257:
            if length >= 2 {
                let tagLength = Int(bytes[start + 1])
                if start + 2 + tagLength <= end {
                    let tag = String(bytes: bytes[(start + 2) ..< (start + 2 + tagLength)], encoding: .utf8) ?? ""
                    let value = String(bytes: bytes[(start + 2 + tagLength) ..< end], encoding: .utf8) ?? ""
                    return "\(bytes[start]) \(tag) \"\(value)\""
                }
            }
        case 43:
            if length >= 4, let keyTag = uint16(start) {
                let digest = bytes[(start + 4) ..< end].map { String(format: "%02X", $0) }.joined()
                return "\(keyTag) \(bytes[start + 2]) \(bytes[start + 3]) \(digest)"
            }
        case 48:
            if length >= 4, let flags = uint16(start) {
                let key = Data(bytes[(start + 4) ..< end]).base64EncodedString()
                return "\(flags) \(bytes[start + 2]) \(bytes[start + 3]) \(key)"
            }
        default:
            break
        }
        return bytes[start ..< end].map { String(format: "%02X", $0) }.joined()
    }

    private static func typeNumber(_ type: String) -> Int? {
        switch type.uppercased() {
        case "A": return 1
        case "NS": return 2
        case "CNAME": return 5
        case "SOA": return 6
        case "PTR": return 12
        case "MX": return 15
        case "TXT": return 16
        case "AAAA": return 28
        case "SRV": return 33
        case "DS": return 43
        case "DNSKEY": return 48
        case "HTTPS": return 65
        case "CAA": return 257
        default: return nil
        }
    }

    /// Record-type name for a numeric type, `TYPE<n>` for types without a common name.
    static func typeName(_ typeNumber: Int) -> String {
        switch typeNumber {
        case 1: return "A"
        case 2: return "NS"
        case 5: return "CNAME"
        case 6: return "SOA"
        case 12: return "PTR"
        case 15: return "MX"
        case 16: return "TXT"
        case 28: return "AAAA"
        case 33: return "SRV"
        case 43: return "DS"
        case 48: return "DNSKEY"
        case 65: return "HTTPS"
        case 257: return "CAA"
        default: return "TYPE\(typeNumber)"
        }
    }
}
