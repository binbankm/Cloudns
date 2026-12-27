import Foundation

/// IP / ASN / geolocation lookup through public IP-intelligence providers, tried in order.
protocol IPLookupServiceProtocol: Sendable {
    func lookupIP(target: String) async throws -> IPLookupResult
}

final class IPLookupService: IPLookupServiceProtocol {
    static let shared = IPLookupService()

    private init() {}

    func lookupIP(target: String) async throws -> IPLookupResult {
        let clean = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bytes = CIDRMatcher.addressBytes(clean) else {
            throw APIError.cloudflareError(String(localized: "Enter a valid IPv4 or IPv6 address."))
        }
        // Public providers have no data for private/reserved space and answer
        // with error payloads that decode as empty results; say so up front.
        guard !Self.isPrivateOrReserved(bytes) else {
            throw APIError.cloudflareError(String(
                localized: "This is a private or reserved address; public lookup providers have no data for it."
            ))
        }

        // Providers in order; the first usable answer wins. Cancellation is not a
        // provider failure and must not fall through to the next provider.
        let providers: [(String) async throws -> IPLookupResult] = [
            queryIPWhois, queryFreeIPAPI, queryIPAPICo
        ]
        for provider in providers {
            try Task.checkCancellation()
            if let result = try? await provider(clean) {
                return result
            }
        }
        try Task.checkCancellation()
        throw APIError.cloudflareError(
            "All IP intelligence lookup providers are currently unreachable or rate limited. Please check your network connection."
        )
    }

    // MARK: - Providers

    private func fetch<T: Decodable>(_ type: T.Type, from urlString: String) async throws -> T {
        guard let url = URL(string: urlString) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("Cloudns-App/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await DiagnosticSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw APIError.invalidResponse
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func queryIPWhois(_ clean: String) async throws -> IPLookupResult {
        struct Connection: Decodable {
            let asn: Int?
            let org: String?
            let isp: String?
        }
        struct Timezone: Decodable {
            let id: String?
            let utc: String?
        }
        struct Response: Decodable {
            let ip: String?
            let success: Bool?
            let country: String?
            let countryCode: String?
            let region: String?
            let city: String?
            let latitude: Double?
            let longitude: Double?
            let connection: Connection?
            let timezone: Timezone?

            enum CodingKeys: String, CodingKey {
                case ip, success, country, region, city, latitude, longitude, connection, timezone
                case countryCode = "country_code"
            }
        }
        let res = try await fetch(Response.self, from: "https://ipwho.is/\(clean)")
        guard res.success ?? true else { throw APIError.invalidResponse }
        let org = res.connection?.org ?? res.connection?.isp
        return try Self.result(
            query: clean,
            ip: res.ip,
            asn: res.connection?.asn.map { "AS\($0)" },
            org: org,
            country: res.country,
            countryCode: res.countryCode,
            city: res.city,
            region: res.region,
            timezone: res.timezone?.id ?? res.timezone?.utc,
            latitude: res.latitude,
            longitude: res.longitude
        )
    }

    private func queryFreeIPAPI(_ clean: String) async throws -> IPLookupResult {
        struct Response: Decodable {
            let ipAddress: String?
            let countryName: String?
            let countryCode: String?
            let timeZone: String?
            let cityName: String?
            let regionName: String?
            let latitude: Double?
            let longitude: Double?
            let asn: String?
        }
        let res = try await fetch(Response.self, from: "https://freeipapi.com/api/json/\(clean)")
        return try Self.result(
            query: clean,
            ip: res.ipAddress,
            asn: Self.normalizedASN(res.asn),
            org: nil,
            country: res.countryName,
            countryCode: res.countryCode,
            city: res.cityName,
            region: res.regionName,
            timezone: res.timeZone,
            latitude: res.latitude,
            longitude: res.longitude
        )
    }

    private func queryIPAPICo(_ clean: String) async throws -> IPLookupResult {
        struct Response: Decodable {
            let ip: String?
            let city: String?
            let region: String?
            let countryName: String?
            let countryCode: String?
            let timezone: String?
            let latitude: Double?
            let longitude: Double?
            let asn: String?
            let org: String?

            enum CodingKeys: String, CodingKey {
                case ip, city, region, timezone, latitude, longitude, asn, org
                case countryName = "country_name"
                case countryCode = "country_code"
            }
        }
        let res = try await fetch(Response.self, from: "https://ipapi.co/\(clean)/json/")
        return try Self.result(
            query: clean,
            ip: res.ip,
            asn: Self.normalizedASN(res.asn),
            org: res.org,
            country: res.countryName,
            countryCode: res.countryCode,
            city: res.city,
            region: res.region,
            timezone: res.timezone,
            latitude: res.latitude,
            longitude: res.longitude
        )
    }

    // MARK: - Normalization

    /// `13335` / `as13335` → `AS13335`, written once here so views show it verbatim.
    private static func normalizedASN(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let upper = raw.uppercased()
        return upper.hasPrefix("AS") ? upper : "AS\(upper)"
    }

    private static func result(
        query: String,
        ip: String?,
        asn: String?,
        org: String?,
        country: String?,
        countryCode: String?,
        city: String?,
        region: String?,
        timezone: String?,
        latitude: Double?,
        longitude: Double?
    ) throws -> IPLookupResult {
        // An error payload (rate limit, reserved address) decodes into an
        // all-empty result, and some providers answer about the caller's own
        // address when the query is rejected. Neither is a lookup result.
        let hasData = asn != nil || org != nil || country != nil || city != nil
        func canonical(_ address: String?) -> [UInt8]? {
            guard let bytes = address.flatMap({ CIDRMatcher.addressBytes($0) }) else { return nil }
            // ::ffff:a.b.c.d and a.b.c.d are the same address.
            if bytes.count == 16, bytes.prefix(10).allSatisfy({ $0 == 0 }),
               bytes[10] == 0xFF, bytes[11] == 0xFF {
                return Array(bytes.suffix(4))
            }
            return bytes
        }
        let sameAddress = canonical(ip) == canonical(query)
        guard hasData, sameAddress else { throw APIError.invalidResponse }
        let isCloudflare = asn == "AS13335" || (org?.lowercased().contains("cloudflare") ?? false)
        return IPLookupResult(
            query: query,
            ip: ip ?? query,
            asn: asn,
            org: (org?.isEmpty == false) ? org : nil,
            country: country,
            countryCode: countryCode,
            city: city,
            region: region,
            timezone: timezone,
            latitude: latitude,
            longitude: longitude,
            isCloudflareAnycast: isCloudflare,
            // Only a real Cloudflare identification is named; other networks are shown by
            // their organization, never as a made-up "cloud provider".
            cloudProvider: isCloudflare ? String(localized: "Cloudflare Anycast") : nil
        )
    }

    /// Private, loopback, link-local, documentation and other special-use ranges
    /// (RFC 6890) that public geolocation providers cannot describe.
    private static func isPrivateOrReserved(_ bytes: [UInt8]) -> Bool {
        if bytes.count == 4 {
            switch (bytes[0], bytes[1]) {
            case (0, _), (10, _), (127, _):
                return true
            case (100, 64 ... 127), (169, 254), (172, 16 ... 31), (192, 168):
                return true
            case (198, 18), (198, 19):
                return true
            case (192, 0) where bytes[2] == 0 || bytes[2] == 2:
                return true
            case (192, 88) where bytes[2] == 99:
                return true
            case (198, 51) where bytes[2] == 100:
                return true
            case (203, 0) where bytes[2] == 113:
                return true
            default:
                return bytes[0] >= 224
            }
        }
        guard bytes.count == 16 else { return true }
        if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 0xFF, bytes[11] == 0xFF {
            return isPrivateOrReserved(Array(bytes.suffix(4)))
        }
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        if bytes.dropLast().allSatisfy({ $0 == 0 }), bytes.last == 1 { return true }
        // Unique-local fc00::/7, link-local fe80::/10, multicast ff00::/8,
        // documentation 2001:db8::/32, discard 100::/64.
        if bytes[0] & 0xFE == 0xFC || bytes[0] == 0xFF { return true }
        if bytes[0] == 0xFE, bytes[1] & 0xC0 == 0x80 { return true }
        if bytes[0] == 0x20, bytes[1] == 0x01, bytes[2] == 0x0D, bytes[3] == 0xB8 { return true }
        if bytes[0] == 0x01, bytes[1] == 0, bytes[2] == 0, bytes[3] == 0 { return true }
        return false
    }
}
