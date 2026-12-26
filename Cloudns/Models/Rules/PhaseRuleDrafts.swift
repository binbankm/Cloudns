import Foundation

// MARK: - PhaseRuleKind

/// Zone entry point rulesets edited through the shared phase rule screen.
///
/// Sources (developers.cloudflare.com, checked 2026-12-24):
/// - Origin Rules: rules/origin-rules (updated 2026-11-27), create-api, parameters — action `route`, phase `http_request_origin`.
/// - Configuration Rules: rules/configuration-rules (2026-08-14), settings (2026-12-22) — action `set_config`, phase `http_config_settings`.
/// - Compression Rules: rules/compression-rules (2026-08-14), settings (2026-04-16) — action `compress_response`, phase `http_response_compression`.
/// - Custom Errors: rules/custom-errors (2026-12-21), parameters (2026-04-16) — action `serve_error`, phase `http_custom_errors`.
enum PhaseRuleKind: String, CaseIterable, Identifiable, Sendable {
    case origin
    case configuration
    case compression
    case customErrors

    var id: String { rawValue }

    var phase: String {
        switch self {
        case .origin: return RulesetPhase.origin
        case .configuration: return RulesetPhase.configSettings
        case .compression: return RulesetPhase.responseCompression
        case .customErrors: return RulesetPhase.customErrors
        }
    }

    var action: String {
        switch self {
        case .origin: return "route"
        case .configuration: return "set_config"
        case .compression: return "compress_response"
        case .customErrors: return "serve_error"
        }
    }

    var feature: CloudflareFeature {
        switch self {
        case .origin: return .originRules
        case .configuration: return .configurationRules
        case .compression: return .compressionRules
        case .customErrors: return .customErrorRules
        }
    }

    /// Writable `action_parameters` keys the form owns. Any other key is preserved on edit.
    var managedParameterKeys: Set<String> {
        switch self {
        case .origin: return ["host_header", "origin", "sni"]
        case .configuration: return Set(ConfigRuleDraft.boolKeys + ConfigRuleDraft.disableKeys + ConfigRuleDraft.stringOptions.map(\.key))
        case .compression: return ["algorithms"]
        case .customErrors: return ["asset_name", "content", "content_type", "status_code"]
        }
    }
}

// MARK: - PhaseRulePayload

/// Builds the JSON for a new rule or for `PATCH .../rules/{rule_id}` (full definition required,
/// see RulePayloadBuilder). Keys of the original `action_parameters` the form does not manage are kept.
enum PhaseRulePayload {
    static func newRule(kind: PhaseRuleKind, expression: String, description: String, enabled: Bool,
                        parameters: [String: Any]) -> [String: Any] {
        var rule: [String: Any] = [
            "action": kind.action,
            "expression": expression,
            "enabled": enabled,
            "action_parameters": parameters
        ]
        let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { rule["description"] = name }
        return rule
    }

    static func editedRule(original: WAFRule, kind: PhaseRuleKind, expression: String, description: String,
                           parameters: [String: Any]) throws -> [String: Any] {
        var body = try RulePayloadBuilder.baseObject(for: original).filter { RulePayloadBuilder.writableKeys.contains($0.key) }
        body["action"] = kind.action
        body["expression"] = expression
        body["enabled"] = original.enabled
        let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            body.removeValue(forKey: "description")
        } else {
            body["description"] = name
        }
        var merged: [String: Any] = original.action == kind.action ? ((body["action_parameters"] as? [String: Any]) ?? [:]) : [:]
        for key in kind.managedParameterKeys {
            merged.removeValue(forKey: key)
        }
        merged.merge(parameters) { _, new in new }
        body["action_parameters"] = merged
        return body
    }

    /// `action_parameters` of a rule as Foundation JSON.
    static func parameters(of rule: WAFRule?) -> [String: Any] {
        guard let rule, let base = try? RulePayloadBuilder.baseObject(for: rule) else { return [:] }
        return (base["action_parameters"] as? [String: Any]) ?? [:]
    }
}

// MARK: - Origin Rules

/// `route` action parameters: `host_header`, `origin { host, port }`, `sni { value }`.
/// Availability table: Host header / SNI / DNS record overrides are Enterprise only; destination port on all plans.
struct OriginRuleDraft: Equatable, Sendable {
    var hostHeader = ""
    var originHost = ""
    var originPort = ""
    var sniValue = ""

    init() {}

    init(parameters: [String: Any]) {
        hostHeader = parameters["host_header"] as? String ?? ""
        let origin = parameters["origin"] as? [String: Any]
        originHost = origin?["host"] as? String ?? ""
        if let port = origin?["port"] as? Int { originPort = String(port) }
        sniValue = (parameters["sni"] as? [String: Any])?["value"] as? String ?? ""
    }

    private func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var port: Int? { Int(trimmed(originPort)) }

    /// Whether the draft uses an Enterprise-only override.
    var usesEnterpriseOverride: Bool {
        !trimmed(hostHeader).isEmpty || !trimmed(originHost).isEmpty || !trimmed(sniValue).isEmpty
    }

    var validationError: String? {
        if !trimmed(originPort).isEmpty {
            guard let port, (1 ... 65_535).contains(port) else {
                return String(localized: "The destination port must be between 1 and 65535.")
            }
        }
        if !usesEnterpriseOverride && trimmed(originPort).isEmpty {
            return String(localized: "Set at least one override.")
        }
        return nil
    }

    func parameters() -> [String: Any] {
        var result: [String: Any] = [:]
        if !trimmed(hostHeader).isEmpty { result["host_header"] = trimmed(hostHeader) }
        var origin: [String: Any] = [:]
        if !trimmed(originHost).isEmpty { origin["host"] = trimmed(originHost) }
        if let port { origin["port"] = port }
        if !origin.isEmpty { result["origin"] = origin }
        if !trimmed(sniValue).isEmpty { result["sni"] = ["value": trimmed(sniValue)] }
        return result
    }
}

// MARK: - Configuration Rules

/// `set_config` action parameters from the official settings list (updated 2026-12-22).
struct ConfigRuleDraft: Equatable, Sendable {
    enum Toggle: String, CaseIterable, Sendable {
        case unset, on, off
    }

    struct StringOption: Sendable {
        let key: String
        let values: [String]
    }

    /// Boolean settings that can be turned on or off.
    static let boolKeys = [
        "automatic_https_rewrites", "bic", "email_obfuscation", "fonts", "hotlink_protection",
        "content_converter", "opportunistic_encryption", "rocket_loader"
    ]
    /// Settings that only accept `true` (turn a feature off for matching requests).
    static let disableKeys = ["disable_google_tag_gateway", "disable_rum", "disable_zaraz"]
    static let stringOptions: [StringOption] = [
        StringOption(key: "ssl", values: ["off", "flexible", "full", "strict", "origin_pull"]),
        StringOption(key: "security_level", values: ["off", "essentially_off", "under_attack"]),
        StringOption(key: "polish", values: ["off", "lossless", "lossy", "webp"]),
        StringOption(key: "request_body_buffering", values: ["standard", "full", "none"]),
        StringOption(key: "response_body_buffering", values: ["standard", "none"])
    ]

    var toggles: [String: Toggle] = [:]
    var disabled: Set<String> = []
    /// Empty string = not set.
    var strings: [String: String] = [:]

    init() {}

    init(parameters: [String: Any]) {
        for key in Self.boolKeys {
            if let value = parameters[key] as? Bool { toggles[key] = value ? .on : .off }
        }
        for key in Self.disableKeys where parameters[key] as? Bool == true {
            disabled.insert(key)
        }
        for option in Self.stringOptions {
            if let value = parameters[option.key] as? String { strings[option.key] = value }
        }
    }

    func toggle(_ key: String) -> Toggle { toggles[key] ?? .unset }

    var usesPolish: Bool { !(strings["polish"] ?? "").isEmpty }

    var settingCount: Int {
        toggles.values.filter { $0 != .unset }.count + disabled.count + strings.values.filter { !$0.isEmpty }.count
    }

    var validationError: String? {
        settingCount == 0 ? String(localized: "Choose at least one setting.") : nil
    }

    func parameters() -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in toggles where value != .unset {
            result[key] = value == .on
        }
        for key in disabled {
            result[key] = true
        }
        for (key, value) in strings where !value.isEmpty {
            result[key] = value
        }
        return result
    }
}

// MARK: - Compression Rules

/// `compress_response` with `algorithms: [{ name }]`. `none`, `auto` and `default` must be last;
/// the list needs at least one item (compression-rules/settings, 2026-04-16).
struct CompressionRuleDraft: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case defaultBehavior = "default"
        case disable = "none"
        case custom
    }

    static let preferenceAlgorithms = ["zstd", "brotli", "gzip"]

    var mode: Mode = .custom
    /// Ordered preferences (subset of `preferenceAlgorithms`).
    var order: [String] = ["zstd", "brotli", "gzip"]
    /// Adds `auto` as the final fallback.
    var fallbackAuto = true

    init() {}

    init(parameters: [String: Any]) {
        let names = ((parameters["algorithms"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        if names == ["default"] {
            mode = .defaultBehavior
        } else if names == ["none"] {
            mode = .disable
        } else if !names.isEmpty {
            mode = .custom
            order = names.filter { Self.preferenceAlgorithms.contains($0) }
            fallbackAuto = names.last == "auto"
        }
    }

    var algorithmNames: [String] {
        switch mode {
        case .defaultBehavior: return ["default"]
        case .disable: return ["none"]
        case .custom: return order + (fallbackAuto ? ["auto"] : [])
        }
    }

    static func isValid(_ names: [String]) -> Bool {
        guard !names.isEmpty else { return false }
        let terminal: Set<String> = ["none", "auto", "default"]
        for (index, name) in names.enumerated() where terminal.contains(name) && index != names.count - 1 {
            return false
        }
        return Set(names).count == names.count
    }

    var validationError: String? {
        Self.isValid(algorithmNames) ? nil : String(localized: "Choose at least one compression algorithm.")
    }

    func parameters() -> [String: Any] {
        ["algorithms": algorithmNames.map { ["name": $0] }]
    }
}

// MARK: - Custom Error Rules

/// `serve_error`: either `asset_name`, or `content` + `content_type`; optional `status_code` 400–999;
/// content up to 10 KB (custom-errors/parameters, 2026-04-16).
struct CustomErrorRuleDraft: Equatable, Sendable {
    enum Source: String, CaseIterable, Sendable {
        case inline, asset
    }

    static let contentTypes = ["text/html", "text/plain", "application/json", "text/xml"]
    static let maxContentBytes = 10 * 1024

    var source: Source = .inline
    var contentType = "text/html"
    var content = ""
    var assetName = ""
    var statusCode = ""

    init() {}

    init(parameters: [String: Any]) {
        if let asset = parameters["asset_name"] as? String, !asset.isEmpty {
            source = .asset
            assetName = asset
        }
        contentType = parameters["content_type"] as? String ?? "text/html"
        content = parameters["content"] as? String ?? ""
        if let code = parameters["status_code"] as? Int { statusCode = String(code) }
    }

    var code: Int? { Int(statusCode.trimmingCharacters(in: .whitespaces)) }

    var validationError: String? {
        let codeText = statusCode.trimmingCharacters(in: .whitespaces)
        if !codeText.isEmpty {
            guard let code, (400 ... 999).contains(code) else {
                return String(localized: "The status code must be between 400 and 999.")
            }
        }
        switch source {
        case .asset:
            if assetName.trimmingCharacters(in: .whitespaces).isEmpty {
                return String(localized: "Enter the custom error asset name.")
            }
        case .inline:
            if content.isEmpty {
                return String(localized: "Enter the response content.")
            }
            if content.utf8.count > Self.maxContentBytes {
                return String(localized: "The response content must be 10 KB or less.")
            }
        }
        return nil
    }

    func parameters() -> [String: Any] {
        var result: [String: Any] = [:]
        switch source {
        case .asset:
            result["asset_name"] = assetName.trimmingCharacters(in: .whitespaces)
            result["content_type"] = contentType
        case .inline:
            result["content"] = content
            result["content_type"] = contentType
        }
        if let code { result["status_code"] = code }
        return result
    }
}
