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
        guard CIDRMatcher.addressBytes(clean) != nil else {
            throw APIError.cloudflareError(String(localized: "Enter a valid IPv4 or IPv6 address."))
        }

        // Providers in order; the first usable answer wins.
        if let result = try? await queryIPWhois(clean) {
            return result
        }
        if let result = try? await queryFreeIPAPI(clean) {
            return result
        }
        if let result = try? await queryIPAPICo(clean) {
            return result
        }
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
        return Self.result(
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
        return Self.result(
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
        return Self.result(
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
    ) -> IPLookupResult {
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
            cloudProvider: isCloudflare ? "Cloudflare Anycast Global Edge" : nil
        )
    }
}
