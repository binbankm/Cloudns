import Foundation

/// Protocol defining Cloudflare SSL/TLS and edge certificates domain service
protocol CertificateServiceProtocol: Sendable {
    func getSSLSettings(zoneId: String) async throws -> (
        sslMode: String,
        alwaysUseHTTPS: Bool,
        automaticHTTPSRewrites: Bool,
        minTLSVersion: String,
        tls13: TLS13Mode,
        opportunisticEncryption: Bool,
        opportunisticOnion: Bool,
        hsts: (enabled: Bool, maxAge: Int, subdomains: Bool, nosniff: Bool, preload: Bool)
    )
    @discardableResult
    func updateSSLMode(zoneId: String, mode: String) async throws -> String
    @discardableResult
    func updateAlwaysUseHTTPS(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateAutomaticHTTPSRewrites(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateMinTLSVersion(zoneId: String, version: String) async throws -> String
    @discardableResult
    func updateTLS13(zoneId: String, mode: TLS13Mode) async throws -> TLS13Mode
    @discardableResult
    func updateOpportunisticEncryption(zoneId: String, isOn: Bool) async throws -> Bool
    @discardableResult
    func updateOpportunisticOnion(zoneId: String, isOn: Bool) async throws -> Bool
    func updateHSTS(zoneId: String, enabled: Bool, maxAge: Int, subdomains: Bool, nosniff: Bool, preload: Bool) async throws
    func getCertificates(zoneId: String) async throws -> [CertificatePack]
    func getUniversalSSLSetting(zoneId: String) async throws -> Bool
    func updateUniversalSSL(zoneId: String, enabled: Bool) async throws
    func deleteCertificatePack(zoneId: String, packId: String) async throws
    func fetchCustomCertificates(zoneId: String) async throws -> [CustomCertificate]
    func deleteCustomCertificate(zoneId: String, certificateId: String) async throws
    func uploadCustomCertificate(zoneId: String, draft: CustomCertificateUploadDraft) async throws
}

/// Concrete domain service for Cloudflare SSL/TLS and edge certificates
final class CertificateService: CertificateServiceProtocol {
    static let shared = CertificateService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    // MARK: - SSL Settings

    func getSSLSettings(zoneId: String) async throws -> (
        sslMode: String,
        alwaysUseHTTPS: Bool,
        automaticHTTPSRewrites: Bool,
        minTLSVersion: String,
        tls13: TLS13Mode,
        opportunisticEncryption: Bool,
        opportunisticOnion: Bool,
        hsts: (enabled: Bool, maxAge: Int, subdomains: Bool, nosniff: Bool, preload: Bool)
    ) {
        var s: ZoneSetting?
        var h: ZoneSetting?
        var r: ZoneSetting?
        var mt: ZoneSetting?
        var t: ZoneSetting?
        var oe: ZoneSetting?
        var oo: ZoneSetting?
        var sh: ZoneSetting?

        // Each setting is read individually: bulk `GET /zones/{id}/settings` is deprecated.
        do {
            async let ssl = ZoneSettingReader.read(zoneId: zoneId, "ssl")
            async let https = ZoneSettingReader.read(zoneId: zoneId, "always_use_https")
            async let rewrites = ZoneSettingReader.read(zoneId: zoneId, "automatic_https_rewrites")
            async let minTLS = ZoneSettingReader.read(zoneId: zoneId, "min_tls_version")
            async let tls13 = ZoneSettingReader.read(zoneId: zoneId, "tls_1_3")
            async let oppEnc = ZoneSettingReader.read(zoneId: zoneId, "opportunistic_encryption")
            async let oppOnion = ZoneSettingReader.read(zoneId: zoneId, "opportunistic_onion")
            async let hsts = ZoneSettingReader.read(zoneId: zoneId, "security_header")

            let (sslRes, httpsRes, rewritesRes, minTLSRes, tls13Res, oppEncRes, oppOnionRes, hstsRes) = await (ssl, https, rewrites, minTLS, tls13, oppEnc, oppOnion, hsts)
            s = sslRes
            h = httpsRes
            r = rewritesRes
            mt = minTLSRes
            t = tls13Res
            oe = oppEncRes
            oo = oppOnionRes
            sh = hstsRes
            try ZoneSettingReader.requireAny([sslRes, httpsRes, rewritesRes, minTLSRes, tls13Res, oppEncRes, oppOnionRes, hstsRes])
        }

        var hstsEnabled = false
        var hstsMaxAge = 2592000
        var hstsSubdomains = false
        var hstsNoSniff = false
        var hstsPreload = false

        if let hstsVal = sh?.value.securityHeaderValue?.strict_transport_security {
            hstsEnabled = hstsVal.enabled
            hstsMaxAge = hstsVal.max_age
            hstsSubdomains = hstsVal.include_subdomains
            hstsNoSniff = hstsVal.nosniff
            hstsPreload = hstsVal.preload ?? false
        }

        return (
            sslMode: s?.value.stringValue ?? "off",
            alwaysUseHTTPS: h?.value.boolValue ?? false,
            automaticHTTPSRewrites: r?.value.boolValue ?? false,
            minTLSVersion: mt?.value.stringValue ?? "1.0",
            tls13: TLS13Mode(apiValue: t?.value.stringValue),
            opportunisticEncryption: oe?.value.boolValue ?? false,
            opportunisticOnion: oo?.value.boolValue ?? false,
            hsts: (enabled: hstsEnabled, maxAge: hstsMaxAge, subdomains: hstsSubdomains, nosniff: hstsNoSniff, preload: hstsPreload)
        )
    }

    @discardableResult
    func updateSSLMode(zoneId: String, mode: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "ssl", value: mode).value.stringValue ?? mode
    }

    @discardableResult
    func updateAlwaysUseHTTPS(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "always_use_https", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateAutomaticHTTPSRewrites(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "automatic_https_rewrites", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateMinTLSVersion(zoneId: String, version: String) async throws -> String {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "min_tls_version", value: version).value.stringValue ?? version
    }

    @discardableResult
    func updateTLS13(zoneId: String, mode: TLS13Mode) async throws -> TLS13Mode {
        // Return what Cloudflare actually stored (on / off / zrt), not what was sent.
        TLS13Mode(apiValue: try await updateSetting(zoneId: zoneId, settingName: "tls_1_3", value: mode.rawValue).value.stringValue)
    }

    @discardableResult
    func updateOpportunisticEncryption(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "opportunistic_encryption", value: isOn ? "on" : "off").value.boolValue
    }

    @discardableResult
    func updateOpportunisticOnion(zoneId: String, isOn: Bool) async throws -> Bool {
        // Return what Cloudflare actually stored, not what was sent.
        try await updateSetting(zoneId: zoneId, settingName: "opportunistic_onion", value: isOn ? "on" : "off").value.boolValue
    }

    func updateHSTS(zoneId: String, enabled: Bool, maxAge: Int, subdomains: Bool, nosniff: Bool, preload: Bool) async throws {
        let payload: [String: Any] = [
            "value": [
                "strict_transport_security": [
                    "enabled": enabled,
                    "max_age": maxAge,
                    "include_subdomains": subdomains,
                    "nosniff": nosniff,
                    "preload": preload
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings/security_header", method: "PATCH", body: data)
        let (setting, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
        guard setting != nil else {
            throw APIError.cloudflareError("Failed to update HSTS settings.")
        }
    }

    // MARK: - Edge Certificates

    func getCertificates(zoneId: String) async throws -> [CertificatePack] {
        let certs: [CertificatePack] = try await PaginatedFetch.allPages(path: "zones/\(zoneId)/ssl/certificate_packs", perPage: 50)
        return certs
    }

    func getUniversalSSLSetting(zoneId: String) async throws -> Bool {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/ssl/universal/settings")
        struct UniversalSSLSettingResult: Codable {
            let enabled: Bool?
        }
        let (setting, _): (UniversalSSLSettingResult?, ResultInfo?) = try await client.performRequest(request)
        guard let enabled = setting?.enabled else {
            throw APIError.decodingError("Universal SSL settings unavailable in response")
        }
        return enabled
    }

    func updateUniversalSSL(zoneId: String, enabled: Bool) async throws {
        let payload = ["enabled": enabled]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/ssl/universal/settings", method: "PATCH", body: data)
        struct UniversalSSLSettingResult: Codable {
            let enabled: Bool?
        }
        let (_, _): (UniversalSSLSettingResult?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteCertificatePack(zoneId: String, packId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/ssl/certificate_packs/\(packId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func fetchCustomCertificates(zoneId: String) async throws -> [CustomCertificate] {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/custom_certificates")
        let (certs, _): ([CustomCertificate]?, ResultInfo?) = try await client.performRequest(request)
        return certs ?? []
    }

    func deleteCustomCertificate(zoneId: String, certificateId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/custom_certificates/\(certificateId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func uploadCustomCertificate(zoneId: String, draft: CustomCertificateUploadDraft) async throws {
        let data = try JSONSerialization.data(withJSONObject: draft.payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/custom_certificates", method: "POST", body: data)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    // MARK: - Generic Setting Helpers

    private func updateSetting(zoneId: String, settingName: String, value: Any) async throws -> ZoneSetting {
        let payload = ["value": value]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/settings/\(settingName)", method: "PATCH", body: data)
        let (setting, _): (ZoneSetting?, ResultInfo?) = try await client.performRequest(request)
        guard let s = setting else {
            throw APIError.cloudflareError(String(localized: "Failed to update \(settingName)."))
        }
        return s
    }
}
