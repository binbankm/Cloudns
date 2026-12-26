import Foundation

struct CustomCertificate: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let hosts: [String]
    let issuer: String?
    let expires_on: String?
    let status: String?
    let signature: String?

    init(id: String, hosts: [String], issuer: String? = "Custom CA", expires_on: String? = nil, status: String? = "active", signature: String? = "Custom") {
        self.id = id
        self.hosts = hosts
        self.issuer = issuer
        self.expires_on = expires_on
        self.status = status
        self.signature = signature
    }
}

// MARK: - Upload draft (Phase 3b)

// POST zones/{zone_id}/custom_certificates
// developers.cloudflare.com/api/resources/custom_certificates/methods/create
// developers.cloudflare.com/ssl/edge-certificates/custom-certificates/uploading/ (updated 2026-06-25):
// bundle_method ubiquitous / optimal / force; type sni_custom (recommended) or legacy_custom.

struct CustomCertificateUploadDraft: Equatable, Sendable {
    enum BundleMethod: String, CaseIterable, Sendable {
        case ubiquitous, optimal, force
    }

    enum CertificateType: String, CaseIterable, Sendable {
        case sniCustom = "sni_custom"
        case legacyCustom = "legacy_custom"
    }

    var certificate = ""
    var privateKey = ""
    var bundleMethod: BundleMethod = .ubiquitous
    var type: CertificateType = .sniCustom

    /// Localized description of what is missing, or nil when the draft can be sent.
    var validationError: String? {
        let cert = certificate.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = privateKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cert.contains("-----BEGIN CERTIFICATE-----") || !cert.contains("-----END CERTIFICATE-----") {
            return String(localized: "Paste the certificate in PEM format (BEGIN CERTIFICATE … END CERTIFICATE).")
        }
        if !key.contains("PRIVATE KEY-----") {
            return String(localized: "Paste the private key in PEM format (BEGIN … PRIVATE KEY).")
        }
        return nil
    }

    var payload: [String: String] {
        [
            "certificate": certificate.trimmingCharacters(in: .whitespacesAndNewlines),
            "private_key": privateKey.trimmingCharacters(in: .whitespacesAndNewlines),
            "bundle_method": bundleMethod.rawValue,
            "type": type.rawValue
        ]
    }
}
