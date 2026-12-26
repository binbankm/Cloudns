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
    /// `https://Example.com:8443/path?q=1` → `example.com`. Returns the trimmed input unchanged
    /// when it has no host part, so the caller's URL construction fails honestly.
    static func host(from input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        if let host = URLComponents(string: withScheme)?.host, !host.isEmpty {
            return host.lowercased()
        }
        return trimmed.lowercased()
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
        guard let url = URL(string: withScheme), url.host != nil else { return nil }
        return url
    }
}

// MARK: - Public resolvers

/// A public DNS-over-HTTPS resolver. The benchmark and the propagation check ask the same six
/// resolvers; they are anycast services, so no city is claimed for an answer.
struct PublicResolver: Sendable {
    let name: String
    let ip: String
    let endpoint: String

    var endpointHost: String {
        URLComponents(string: endpoint)?.host ?? endpoint
    }

    static let all: [PublicResolver] = [
        PublicResolver(name: "Cloudflare", ip: "1.1.1.1", endpoint: "https://1.1.1.1/dns-query"),
        PublicResolver(name: "Google Public", ip: "8.8.8.8", endpoint: "https://dns.google/resolve"),
        PublicResolver(name: "Quad9", ip: "9.9.9.9", endpoint: "https://dns.quad9.net/dns-query"),
        PublicResolver(name: "OpenDNS", ip: "208.67.222.222", endpoint: "https://doh.opendns.com/dns-query"),
        PublicResolver(name: "AliDNS", ip: "223.5.5.5", endpoint: "https://dns.alidns.com/resolve"),
        PublicResolver(name: "DNSPod", ip: "119.29.29.29", endpoint: "https://doh.pub/dns-query")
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
