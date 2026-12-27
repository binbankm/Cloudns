import Foundation

/// RDAP domain lookup, with the rdap.org gateway and an authoritative-DNS check as fallbacks.
protocol WhoisServiceProtocol: Sendable {
    func lookup(domain: String) async throws -> WhoisInfo
}

public actor WhoisService: WhoisServiceProtocol {
    public static let shared = WhoisService()
    private let session = DiagnosticSession.shared
    /// IANA RDAP bootstrap document, fetched once per launch.
    private var bootstrapServices: [[Any]]?

    public func lookup(domain: String) async throws -> WhoisInfo {
        let name = DiagnosticInput.host(from: domain)
        guard name.contains("."), let tld = name.split(separator: ".").last.map(String.init) else {
            throw APIError.invalidURL
        }

        // 1. Try RDAP lookup
        do {
            let base = try await getRdapBase(forTLD: tld)
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            let joined = base.hasSuffix("/") ? "\(base)domain/\(encoded)" : "\(base)/domain/\(encoded)"
            guard let url = URL(string: joined) else { throw APIError.invalidURL }

            return try await fetchRDAP(url: url, domain: name, isRedirect: false)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            // 2. Fallback: Try Global rdap.org universal gateway
            let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            if let rdapOrgUrl = URL(string: "https://rdap.org/domain/\(encoded)") {
                if let info = try? await fetchRDAP(url: rdapOrgUrl, domain: name, isRedirect: true) {
                    return info
                }
            }

            // 3. Fallback: Authoritative DNS Discovery (for subdomains like .us.kg or unlisted ccTLDs)
            if let dnsInfo = try? await fallbackDNSLookup(domain: name) {
                return dnsInfo
            }

            throw error
        }
    }

    private func fetchRDAP(url: URL, domain: String, isRedirect: Bool) async throws -> WhoisInfo {
        // Enforce HTTPS
        var finalUrl = url
        if url.scheme?.lowercased() == "http", var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = "https"
            if let upgraded = components.url {
                finalUrl = upgraded
            }
        }

        // RDAP link hrefs come from the registry response: https only, so a
        // crafted link cannot turn this into a file:// or plaintext fetch.
        guard finalUrl.scheme?.lowercased() == "https", finalUrl.host != nil else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: finalUrl)
        request.timeoutInterval = 10
        request.setValue("application/rdap+json, application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 404 {
            throw APIError.cloudflareError("Domain not found in RDAP registry.")
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw APIError.cloudflareError(String(localized: "RDAP registry returned status \(http.statusCode)"))
        }

        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw APIError.decodingError("Unable to parse RDAP payload.")
        }

        let parsed = parseRDAP(obj, domain: domain)

        // Follow redirect links if expiration is missing and not yet redirected
        if parsed.expires == nil && !isRedirect {
            if let links = obj["links"] as? [[String: Any]],
               let related = links.first(where: { ($0["rel"] as? String) == "related" || ($0["rel"] as? String) == "registrar" }),
               let href = related["href"] as? String,
               let redirectUrl = URL(string: href) {
                if let redirectedParsed = try? await fetchRDAP(url: redirectUrl, domain: domain, isRedirect: true) {
                    return WhoisInfo(
                        domain: parsed.domain,
                        statuses: redirectedParsed.statuses.isEmpty ? parsed.statuses : redirectedParsed.statuses,
                        registrar: redirectedParsed.registrar ?? parsed.registrar,
                        created: redirectedParsed.created ?? parsed.created,
                        updated: redirectedParsed.updated ?? parsed.updated,
                        expires: redirectedParsed.expires ?? parsed.expires,
                        nameservers: redirectedParsed.nameservers.isEmpty ? parsed.nameservers : redirectedParsed.nameservers
                    )
                }
            }
        }
        return parsed
    }

    private func getRdapBase(forTLD tld: String) async throws -> String {
        let services: [[Any]]
        if let bootstrapServices {
            services = bootstrapServices
        } else {
            guard let url = URL(string: "https://data.iana.org/rdap/dns.json") else {
                throw APIError.invalidURL
            }
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
                throw APIError.invalidResponse
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let parsed = obj["services"] as? [[Any]] else {
                throw APIError.decodingError("Unable to parse IANA RDAP bootstrap data.")
            }
            bootstrapServices = parsed
            services = parsed
        }
        for service in services where service.count >= 2 {
            guard let tlds = service[0] as? [String], let urls = service[1] as? [String] else { continue }
            if tlds.contains(tld) {
                // Prefer HTTPS endpoint
                if let httpsBase = urls.first(where: { $0.hasPrefix("https://") }) {
                    return httpsBase
                }
                if let first = urls.first {
                    return first.replacingOccurrences(of: "http://", with: "https://")
                }
            }
        }
        return "https://rdap.org/"
    }

    private func fallbackDNSLookup(domain: String) async throws -> WhoisInfo? {
        guard var comp = URLComponents(string: "https://1.1.1.1/dns-query") else { return nil }
        comp.queryItems = [
            URLQueryItem(name: "name", value: domain),
            URLQueryItem(name: "type", value: "NS")
        ]
        guard let url = comp.url else { return nil }

        var req = URLRequest(url: url)
        req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 6.0

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }

        struct DoHAns: Codable {
            let name: String
            let type: Int
            let data: String
        }
        struct DoHResp: Codable {
            let Status: Int
            let Answer: [DoHAns]?
        }

        guard let doh = try? JSONDecoder().decode(DoHResp.self, from: data) else { return nil }
        // NXDOMAIN (or any DNS error) is not a registration record, and the
        // authority section of a subdomain answer is the parent zone's NS set,
        // not this name's delegation. Only a NOERROR answer section counts.
        guard doh.Status == 0 else { return nil }
        let nsRecords = (doh.Answer ?? []).filter { $0.type == 2 }.map {
            $0.data.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }

        guard !nsRecords.isEmpty else { return nil }

        var provider: String?
        let lower = nsRecords.joined(separator: " ").lowercased()
        if lower.contains("cloudflare.com") {
            provider = "Cloudflare"
        } else if lower.contains("awsdns") {
            provider = "Amazon Route 53"
        } else if lower.contains("googledomains") || lower.contains("google") {
            provider = "Google Cloud DNS"
        } else if lower.contains("dnspod") {
            provider = "Tencent DNSPod"
        } else if lower.contains("alidns") {
            provider = "Alibaba Cloud DNS"
        }

        return WhoisInfo(
            domain: domain,
            dnsProvider: provider,
            created: nil,
            updated: nil,
            expires: nil,
            nameservers: nsRecords
        )
    }

    private func parseRDAP(_ obj: [String: Any], domain: String) -> WhoisInfo {
        let statuses = obj["status"] as? [String] ?? []
        let allEvents = extractEvents(from: obj)

        func eventDate(_ actionMatch: (String) -> Bool) -> Date? {
            guard let raw = allEvents.first(where: {
                guard let action = ($0["eventAction"] as? String)?.lowercased() else { return false }
                // "last update of RDAP database" describes the registry's database,
                // not this domain; it must never pose as the domain's updated date.
                return !action.contains("rdap database") && actionMatch(action)
            })?["eventDate"] as? String else { return nil }
            return isoDate(raw)
        }

        let nameservers = (obj["nameservers"] as? [[String: Any]])?.compactMap { $0["ldhName"] as? String } ?? []
        return WhoisInfo(
            domain: (obj["ldhName"] as? String) ?? domain,
            statuses: statuses,
            registrar: extractRegistrarName(obj["entities"]),
            created: eventDate({ $0 == "registration" || $0 == "reregistration" })
                ?? eventDate({ $0.contains("registration") && !$0.contains("expiration") }),
            updated: eventDate({ $0 == "last changed" })
                ?? eventDate({ $0.contains("last changed") || $0.contains("update") }),
            // The registry "expiration" event, not a registrar's earlier
            // "registrar registration expiration" when both are present.
            expires: eventDate({ $0 == "expiration" })
                ?? eventDate({ $0.contains("expiration") }),
            nameservers: nameservers
        )
    }

    private func extractEvents(from node: Any) -> [[String: Any]] {
        var found: [[String: Any]] = []
        if let dict = node as? [String: Any] {
            if let events = dict["events"] as? [[String: Any]] {
                found.append(contentsOf: events)
            }
            if let entities = dict["entities"] as? [[String: Any]] {
                for entity in entities {
                    found.append(contentsOf: extractEvents(from: entity))
                }
            }
        }
        return found
    }

    private func extractRegistrarName(_ node: Any?) -> String? {
        guard let entities = node as? [[String: Any]] else { return nil }
        for entity in entities {
            let roles = entity["roles"] as? [String] ?? []
            if roles.contains("registrar") {
                if let vcard = entity["vcardArray"] as? [Any], vcard.count >= 2, let properties = vcard[1] as? [[Any]] {
                    for prop in properties where prop.count >= 4 {
                        if (prop[0] as? String) == "fn", let name = prop[3] as? String {
                            return name
                        }
                    }
                }
                if let handle = entity["handle"] as? String {
                    return handle
                }
            }
        }
        return nil
    }

    private func isoDate(_ str: String) -> Date? {
        DateFormatters.parseISO8601(str)
    }
}
