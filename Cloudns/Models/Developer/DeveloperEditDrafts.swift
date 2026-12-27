import Foundation

// MARK: - AI Gateway editing (Phase 3b)

// PUT accounts/{account_id}/ai-gateway/gateways/{id} replaces the configuration and requires
// cache_invalidate_on_update, cache_ttl, collect_logs, rate_limiting_interval and rate_limiting_limit.
// The draft starts from the GET result and only sends documented request fields, so settings the app
// does not edit (DLP, guardrails, spend limits, OTel…) are written back unchanged.

struct AIGatewayEditDraft: Equatable, Sendable {
    static let writableKeys: Set<String> = [
        "cache_invalidate_on_update", "cache_ttl", "collect_logs", "rate_limiting_interval", "rate_limiting_limit",
        "authentication", "byok_only", "dlp", "guardrails", "log_classification", "log_management",
        "log_management_strategy", "logpush", "logpush_public_key", "otel", "rate_limiting_technique",
        "retry_backoff", "retry_delay", "retry_max_attempts", "spend_limits", "store_id", "stripe",
        "workers_ai_billing_mode", "zdr"
    ]

    var collectLogs = true
    var cacheTTL = 0
    var cacheInvalidateOnUpdate = false
    var rateLimit = 0
    var rateInterval = 0
    var rateTechnique = "fixed"
    var authentication = false
    /// Authentication cannot be turned off once enabled (API docs).
    var authenticationLocked = false
    var raw: [String: JSONValue] = [:]

    init() {}

    init(raw json: JSONValue) {
        let dict = json.objectValue ?? [:]
        raw = dict
        collectLogs = dict["collect_logs"]?.boolValue ?? true
        cacheTTL = dict["cache_ttl"]?.intValue ?? 0
        cacheInvalidateOnUpdate = dict["cache_invalidate_on_update"]?.boolValue ?? false
        rateLimit = dict["rate_limiting_limit"]?.intValue ?? 0
        rateInterval = dict["rate_limiting_interval"]?.intValue ?? 0
        rateTechnique = dict["rate_limiting_technique"]?.stringValue ?? "fixed"
        authentication = dict["authentication"]?.boolValue ?? false
        authenticationLocked = authentication
    }

    var isValid: Bool { cacheTTL >= 0 && rateLimit >= 0 && rateInterval >= 0 }

    func payload() -> JSONValue {
        var body = raw.filter { Self.writableKeys.contains($0.key) }
        body["collect_logs"] = .bool(collectLogs)
        body["cache_ttl"] = .number(Double(max(0, cacheTTL)))
        body["cache_invalidate_on_update"] = .bool(cacheInvalidateOnUpdate)
        body["rate_limiting_limit"] = .number(Double(max(0, rateLimit)))
        body["rate_limiting_interval"] = .number(Double(max(0, rateInterval)))
        body["rate_limiting_technique"] = .string(rateTechnique)
        body["authentication"] = .bool(authentication || authenticationLocked)
        return .object(body)
    }
}

// MARK: - Hyperdrive editing (Phase 3b)

// PATCH accounts/{account_id}/hyperdrive/configs/{id}: every field optional; when `host` is sent
// `port` must be sent too (Public Database origin). The password is write-only, so it is only
// included when the user typed a new one.

struct HyperdriveEditDraft: Equatable, Sendable {
    var name: String
    var host: String
    var port: String
    var database: String
    var user: String
    var newPassword = ""
    var cachingDisabled: Bool
    var maxAge: Int
    var staleWhileRevalidate: Int
    let original: HyperdriveConfig

    init(config: HyperdriveConfig) {
        original = config
        name = config.name
        host = config.origin?.host ?? ""
        port = config.origin?.port.map(String.init) ?? ""
        database = config.origin?.database ?? ""
        user = config.origin?.user ?? ""
        cachingDisabled = config.caching?.disabled ?? false
        maxAge = config.caching?.maxAge ?? 60
        staleWhileRevalidate = config.caching?.staleWhileRevalidate ?? 15
    }

    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if hostChanged || portChanged {
            guard let value = Int(port), (1 ... 65535).contains(value), !host.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        }
        return (1 ... 3600).contains(maxAge) && staleWhileRevalidate >= 0
    }

    private var hostChanged: Bool { host.trimmingCharacters(in: .whitespaces) != (original.origin?.host ?? "") }
    private var portChanged: Bool { Int(port) != original.origin?.port }

    func payload() -> JSONValue {
        var body: [String: JSONValue] = [:]
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        if trimmedName != original.name { body["name"] = .string(trimmedName) }

        var origin: [String: JSONValue] = [:]
        if hostChanged || portChanged {
            origin["host"] = .string(host.trimmingCharacters(in: .whitespaces))
            if let value = Int(port) { origin["port"] = .number(Double(value)) }
        }
        let trimmedDB = database.trimmingCharacters(in: .whitespaces)
        if trimmedDB != (original.origin?.database ?? "") { origin["database"] = .string(trimmedDB) }
        let trimmedUser = user.trimmingCharacters(in: .whitespaces)
        if trimmedUser != (original.origin?.user ?? "") { origin["user"] = .string(trimmedUser) }
        if !newPassword.isEmpty { origin["password"] = .string(newPassword) }
        if !origin.isEmpty { body["origin"] = .object(origin) }

        let originalCaching = original.caching
        if cachingDisabled != (originalCaching?.disabled ?? false)
            || (!cachingDisabled && (maxAge != (originalCaching?.maxAge ?? 60) || staleWhileRevalidate != (originalCaching?.staleWhileRevalidate ?? 15))) {
            body["caching"] = cachingDisabled
                ? .object(["disabled": .bool(true)])
                : .object([
                    "disabled": .bool(false),
                    "max_age": .number(Double(maxAge)),
                    "stale_while_revalidate": .number(Double(staleWhileRevalidate))
                ])
        }
        return .object(body)
    }
}
