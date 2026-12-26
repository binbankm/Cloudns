import Foundation

// MARK: - Standalone Health Checks (Phase 3b)

// zones/{zone_id}/healthchecks  GET / POST, /{id} GET / PUT / PATCH / DELETE
// developers.cloudflare.com/api/resources/healthchecks/ (checked 2026-12-24); authorization lists
// API Token and "API Email + API Key". Plan table: developers.cloudflare.com/health-checks/
// (Free 0, Pro 10, Business 50, Enterprise 1,000). ALL_REGIONS is "BUSINESS and ENTERPRISE customers only".

struct HealthCheck: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let address: String
    let type: String
    let status: String
    let suspended: Bool
    let failureReason: String?
    let description: String?
    let interval: Int?
    let modifiedOn: String?
    let raw: JSONValue

    init?(json: JSONValue) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        name = json["name"]?.stringValue ?? id
        address = json["address"]?.stringValue ?? ""
        type = json["type"]?.stringValue ?? "HTTP"
        status = json["status"]?.stringValue ?? "unknown"
        suspended = json["suspended"]?.boolValue ?? false
        failureReason = json["failure_reason"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        description = json["description"]?.stringValue
        interval = json["interval"]?.intValue
        modifiedOn = json["modified_on"]?.stringValue
        raw = json
    }
}

struct HealthCheckDraft: Equatable, Sendable {
    static let types = ["HTTP", "HTTPS", "TCP"]
    static let methods = ["GET", "HEAD"]
    static let regions = ["WNAM", "ENAM", "WEU", "EEU", "NSAM", "SSAM", "OC", "ME", "NAF", "SAF", "IN", "SEAS", "NEAS", "ALL_REGIONS"]
    static let allRegions = "ALL_REGIONS"

    var name = ""
    var address = ""
    var description = ""
    var type = "HTTP"
    var method = "GET"
    var path = "/"
    /// Empty = use the default port (80 HTTP / 443 HTTPS / 80 TCP).
    var port = ""
    var expectedCodes = "200"
    var expectedBody = ""
    var followRedirects = false
    var allowInsecure = false
    var interval = 60
    var timeout = 5
    var retries = 2
    var consecutiveFails = 1
    var consecutiveSuccesses = 1
    var suspended = false
    var regions: Set<String> = []

    init() {}

    init(check: HealthCheck) {
        let json = check.raw
        let http = json["http_config"]
        let tcp = json["tcp_config"]
        name = check.name
        address = check.address
        description = check.description ?? ""
        type = check.type.uppercased()
        method = http?["method"]?.stringValue ?? "GET"
        path = http?["path"]?.stringValue ?? "/"
        port = (http?["port"]?.intValue ?? tcp?["port"]?.intValue).map(String.init) ?? ""
        expectedCodes = (http?["expected_codes"]?.arrayValue ?? []).compactMap(\.stringValue).joined(separator: ", ")
        expectedBody = http?["expected_body"]?.stringValue ?? ""
        followRedirects = http?["follow_redirects"]?.boolValue ?? false
        allowInsecure = http?["allow_insecure"]?.boolValue ?? false
        interval = json["interval"]?.intValue ?? 60
        timeout = json["timeout"]?.intValue ?? 5
        retries = json["retries"]?.intValue ?? 2
        consecutiveFails = json["consecutive_fails"]?.intValue ?? 1
        consecutiveSuccesses = json["consecutive_successes"]?.intValue ?? 1
        suspended = check.suspended
        regions = Set((json["check_regions"]?.arrayValue ?? []).compactMap(\.stringValue))
    }

    var isHTTP: Bool { type != "TCP" }

    /// "200, 2xx" -> ["200", "2xx"]; tokens must be 3 chars of digits or a digit followed by "xx".
    static func parseCodes(_ text: String) -> [String]? {
        let tokens = text.split(whereSeparator: { $0 == "," || $0 == " " }).map { String($0).lowercased() }
        guard !tokens.isEmpty else { return nil }
        for token in tokens {
            let isCode = token.count == 3 && token.allSatisfy(\.isNumber)
            let isRange = token.count == 3 && token.first?.isNumber == true && token.hasSuffix("xx")
            guard isCode || isRange else { return nil }
        }
        return tokens
    }

    static func isValidName(_ name: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return !name.isEmpty && name.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    func validationError(allRegionsBlocked: Bool) -> String? {
        if !Self.isValidName(name.trimmingCharacters(in: .whitespaces)) {
            return String(localized: "Name may only contain letters, numbers, hyphens and underscores.")
        }
        if address.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(localized: "Enter the origin hostname or IP address.")
        }
        if !port.isEmpty, Int(port).map({ (1 ... 65_535).contains($0) }) != true {
            return String(localized: "Port must be between 1 and 65535.")
        }
        if isHTTP, Self.parseCodes(expectedCodes) == nil {
            return String(localized: "Expected codes must look like 200 or 2xx, separated by commas.")
        }
        if allRegionsBlocked, regions.contains(Self.allRegions) {
            return String(localized: "All Regions requires a Business or Enterprise plan.")
        }
        return nil
    }

    /// Body for POST (create) and PUT (full update). Unset port falls back to the API default.
    func body() -> JSONValue {
        var body: [String: JSONValue] = [
            "name": .string(name.trimmingCharacters(in: .whitespaces)),
            "address": .string(address.trimmingCharacters(in: .whitespaces)),
            "description": .string(description),
            "type": .string(type),
            "interval": .number(Double(interval)),
            "timeout": .number(Double(timeout)),
            "retries": .number(Double(retries)),
            "consecutive_fails": .number(Double(consecutiveFails)),
            "consecutive_successes": .number(Double(consecutiveSuccesses)),
            "suspended": .bool(suspended),
            "check_regions": regions.isEmpty ? .null : .array(regions.sorted().map(JSONValue.string))
        ]
        let portValue = Int(port)
        if isHTTP {
            var http: [String: JSONValue] = [
                "method": .string(method),
                "path": .string(path.isEmpty ? "/" : path),
                "expected_codes": .array((Self.parseCodes(expectedCodes) ?? ["200"]).map(JSONValue.string)),
                "expected_body": .string(expectedBody),
                "follow_redirects": .bool(followRedirects),
                "allow_insecure": .bool(allowInsecure)
            ]
            if let portValue { http["port"] = .number(Double(portValue)) }
            body["http_config"] = .object(http)
        } else {
            var tcp: [String: JSONValue] = ["method": .string("connection_established")]
            if let portValue { tcp["port"] = .number(Double(portValue)) }
            body["tcp_config"] = .object(tcp)
        }
        return .object(body)
    }
}

// MARK: - Health check preview result

/// Outcome of a one-off preview run. `pending` means Cloudflare had not reported a result yet
/// when polling stopped.
enum HealthCheckPreviewOutcome: Equatable, Sendable {
    case healthy
    case unhealthy(reason: String?)
    case pending

    init(check: HealthCheck?) {
        switch check?.status.lowercased() {
        case "healthy": self = .healthy
        case "unhealthy": self = .unhealthy(reason: check?.failureReason)
        default: self = .pending
        }
    }

    /// True once polling can stop.
    var isFinal: Bool { self != .pending }
}
