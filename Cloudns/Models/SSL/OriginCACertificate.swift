import CryptoKit
import Foundation

// MARK: - Origin CA certificates

// Docs: GET/POST /certificates, GET/DELETE /certificates/{certificate_id} ("Origin CA").
// Verified 2026-12-25 on the test zone with a Global API Key: list, create (origin-ecc, 7 days) and revoke all succeed.

struct OriginCACertificate: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var certificate: String?
    var hostnames: [String]?
    var expiresOn: String?
    var requestType: String?
    var requestedValidity: Int?
    var csr: String?

    enum CodingKeys: String, CodingKey {
        case id, certificate, hostnames, csr
        case expiresOn = "expires_on"
        case requestType = "request_type"
        case requestedValidity = "requested_validity"
    }

    /// `expires_on` comes as "2027-01-01 06:41:00 +0000 UTC".
    var expiryDate: Date? {
        guard let raw = expiresOn else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        let trimmed = raw.replacingOccurrences(of: " UTC", with: "")
        return formatter.date(from: trimmed) ?? DateFormatters.parseISO8601(raw)
    }

    var typeLabel: String {
        switch requestType {
        case "origin-ecc": return "ECC"
        case "origin-rsa": return "RSA"
        default: return requestType ?? ""
        }
    }
}

/// Input for `POST /certificates`.
struct OriginCACreateDraft: Equatable, Sendable {
    /// Validity periods accepted by `requested_validity` (days).
    static let validityOptions = [7, 30, 90, 365, 730, 1095, 5475]

    var hostnamesText = ""
    var validity = 5475
    /// true → the app generates an ECC P-256 key and CSR on the device; false → the user pastes a CSR.
    var generateKey = true
    var pastedCSR = ""
    /// Key type of a pasted CSR (the app cannot read it from the PEM text).
    var pastedRequestType = "origin-rsa"

    /// The device-generated key is ECC P-256.
    var requestType: String { generateKey ? "origin-ecc" : pastedRequestType }

    var hostnames: [String] {
        var seen = Set<String>()
        return hostnamesText
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var isValid: Bool {
        !hostnames.isEmpty && hostnames.count <= 100
            && (generateKey || pastedCSR.contains("BEGIN CERTIFICATE REQUEST"))
    }

    func body(csr: String, requestType: String) -> [String: Any] {
        ["csr": csr, "hostnames": hostnames, "request_type": requestType, "requested_validity": validity]
    }
}

/// Builds a PKCS#10 certificate signing request for an ECC P-256 key with CryptoKit (no third-party code).
enum OriginCSRBuilder {
    struct Output {
        let csrPEM: String
        let privateKeyPEM: String
    }

    static func make(commonName: String, key: P256.Signing.PrivateKey = P256.Signing.PrivateKey()) throws -> Output {
        let info = certificationRequestInfo(commonName: commonName, publicKeyInfo: key.publicKey.derRepresentation)
        let signature = try key.signature(for: info).derRepresentation
        let csr = DER.sequence([
            info,
            DER.sequence([DER.ecdsaWithSHA256]),
            DER.bitString(signature)
        ])
        return Output(csrPEM: pem(csr, label: "CERTIFICATE REQUEST"), privateKeyPEM: key.pemRepresentation)
    }

    /// CertificationRequestInfo ::= SEQUENCE { version 0, subject CN=<name>, SubjectPublicKeyInfo, [0] attributes (empty) }
    static func certificationRequestInfo(commonName: String, publicKeyInfo: Data) -> Data {
        let subject = DER.sequence([
            DER.set([DER.sequence([DER.commonNameOID, DER.utf8String(commonName)])])
        ])
        return DER.sequence([DER.integerZero, subject, publicKeyInfo, Data([0xA0, 0x00])])
    }

    static func pem(_ der: Data, label: String) -> String {
        let base64 = der.base64EncodedString()
        var lines: [String] = []
        var index = base64.startIndex
        while index < base64.endIndex {
            let end = base64.index(index, offsetBy: 64, limitedBy: base64.endIndex) ?? base64.endIndex
            lines.append(String(base64[index ..< end]))
            index = end
        }
        return "-----BEGIN \(label)-----\n" + lines.joined(separator: "\n") + "\n-----END \(label)-----\n"
    }

    /// Minimal DER encoder for the structures above.
    enum DER {
        static let integerZero = Data([0x02, 0x01, 0x00])
        /// 2.5.4.3 (commonName)
        static let commonNameOID = Data([0x06, 0x03, 0x55, 0x04, 0x03])
        /// 1.2.840.10045.4.3.2 (ecdsa-with-SHA256)
        static let ecdsaWithSHA256 = Data([0x06, 0x08, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02])

        static func length(_ count: Int) -> Data {
            if count < 0x80 { return Data([UInt8(count)]) }
            var bytes: [UInt8] = []
            var value = count
            while value > 0 {
                bytes.insert(UInt8(value & 0xFF), at: 0)
                value >>= 8
            }
            return Data([0x80 | UInt8(bytes.count)] + bytes)
        }

        static func tlv(_ tag: UInt8, _ content: Data) -> Data {
            Data([tag]) + length(content.count) + content
        }

        static func sequence(_ items: [Data]) -> Data { tlv(0x30, items.reduce(Data(), +)) }
        static func set(_ items: [Data]) -> Data { tlv(0x31, items.reduce(Data(), +)) }
        static func utf8String(_ text: String) -> Data { tlv(0x0C, Data(text.utf8)) }
        static func bitString(_ bytes: Data) -> Data { tlv(0x03, Data([0x00]) + bytes) }
    }
}
