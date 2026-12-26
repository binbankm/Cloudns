import Foundation
import Security

/// SSL/TLS certificate inspection: reads the chain the host presents in the handshake.
protocol CertInspectServiceProtocol: Sendable {
    func inspectSSLCertificate(domain: String) async throws -> SSLCertDetails
}

final class CertInspectService: CertInspectServiceProtocol {
    static let shared = CertInspectService()

    private init() {}

    func inspectSSLCertificate(domain: String) async throws -> SSLCertDetails {
        let (host, port) = DiagnosticInput.hostAndPort(from: domain)
        guard !host.isEmpty else { throw APIError.invalidURL }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.port = port
        components.path = "/"
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"

        let probe = TLSProbe()
        let session = DiagnosticSession.make(delegate: probe)
        defer { session.invalidateAndCancel() }
        let (_, response) = try await session.data(for: request)

        guard let trust = probe.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            throw APIError.cloudflareError(String(localized: "The host did not present a certificate."))
        }

        let httpResponse = response as? HTTPURLResponse
        let serverHeader = httpResponse?.value(forHTTPHeaderField: "server") ?? ""
        let isCloudflare = serverHeader.lowercased().contains("cloudflare")
            || httpResponse?.value(forHTTPHeaderField: "cf-ray") != nil

        let validity = Self.validity(of: leaf)
        return SSLCertDetails(
            host: host,
            commonName: Self.commonName(of: leaf),
            issuer: chain.count > 1 ? SecCertificateCopySubjectSummary(chain[1]) as? String : nil,
            serialNumber: Self.serialNumber(of: leaf),
            chainNames: chain.map { SecCertificateCopySubjectSummary($0) as? String ?? host },
            validFrom: validity.from,
            validUntil: validity.until,
            sans: Self.dnsNames(of: leaf),
            protocolNegotiated: probe.tlsVersionName,
            cipherSuite: probe.cipherSuiteName,
            keyTypeAndBits: Self.keyDescription(of: leaf),
            isCloudflareEdge: isCloudflare
        )
    }

    // MARK: - Certificate fields

    private static func commonName(of certificate: SecCertificate) -> String? {
        var commonName: CFString?
        guard SecCertificateCopyCommonName(certificate, &commonName) == errSecSuccess else { return nil }
        return commonName as? String
    }

    private static func serialNumber(of certificate: SecCertificate) -> String? {
        guard let data = SecCertificateCopySerialNumberData(certificate, nil) as? Data, !data.isEmpty else {
            return nil
        }
        return data.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    /// Not-before / not-after parsed from the DER encoding (`SecCertificateCopyValues`
    /// is macOS-only, so iOS needs the raw bytes).
    private static func validity(of certificate: SecCertificate) -> (from: Date?, until: Date?) {
        guard let tbs = tbsCertificate(of: certificate) else { return (nil, nil) }
        var reader = DERReader(bytes: tbs)
        // [0] version (optional), serial, signature, issuer, then validity.
        if reader.peekTag() == 0xA0 { _ = reader.readTLV() }
        _ = reader.readTLV()
        _ = reader.readTLV()
        _ = reader.readTLV()
        guard let validity = reader.readTLV() else { return (nil, nil) }
        var dates = DERReader(bytes: validity.content)
        return (dates.readTime(), dates.readTime())
    }

    /// DNS names from the subject-alternative-name extension (OID 2.5.29.17).
    private static func dnsNames(of certificate: SecCertificate) -> [String] {
        guard let tbs = tbsCertificate(of: certificate) else { return [] }
        var reader = DERReader(bytes: tbs)
        while let element = reader.readTLV() {
            // Extensions live in the [3] explicit tag at the end of the TBS.
            guard element.tag == 0xA3 else { continue }
            var explicit = DERReader(bytes: element.content)
            guard let sequence = explicit.readTLV() else { return [] }
            var extensions = DERReader(bytes: sequence.content)
            while let ext = extensions.readTLV() {
                var fields = DERReader(bytes: ext.content)
                guard let oid = fields.readTLV(), oid.tag == 0x06,
                      oid.content == [0x55, 0x1D, 0x11] else { continue }
                var value = fields.readTLV()
                if value?.tag == 0x01 { value = fields.readTLV() }
                guard let octet = value, octet.tag == 0x04 else { return [] }
                var names = DERReader(bytes: octet.content)
                guard let generalNames = names.readTLV() else { return [] }
                var entries = DERReader(bytes: generalNames.content)
                var result: [String] = []
                while let entry = entries.readTLV() {
                    // dNSName is context-specific primitive [2], IA5String content.
                    if entry.tag == 0x82, let name = String(bytes: entry.content, encoding: .ascii) {
                        result.append(name)
                    }
                }
                return result
            }
        }
        return []
    }

    private static func tbsCertificate(of certificate: SecCertificate) -> [UInt8]? {
        let data = SecCertificateCopyData(certificate) as Data
        var reader = DERReader(bytes: [UInt8](data))
        guard let certificateSequence = reader.readTLV() else { return nil }
        var fields = DERReader(bytes: certificateSequence.content)
        return fields.readTLV()?.content
    }

    private static func keyDescription(of certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let attributes = SecKeyCopyAttributes(key) as? [String: Any],
              let bits = attributes[kSecAttrKeySizeInBits as String] as? Int else {
            return nil
        }
        let type = attributes[kSecAttrKeyType as String] as? String
        if type == (kSecAttrKeyTypeECSECPrimeRandom as String) {
            return "ECDSA \(bits) bits (P-\(bits))"
        }
        if type == (kSecAttrKeyTypeRSA as String) {
            return "RSA \(bits) bits"
        }
        return "\(bits) bits"
    }
}

// MARK: - Handshake probe

/// Captures the server trust and the negotiated TLS parameters of one request.
///
/// The trust is accepted as presented — including an expired or self-signed certificate — because
/// inspecting exactly those certificates is the point of the tool. The probe sends a bare `HEAD`
/// with no credentials or body, and the result is only ever displayed, never trusted for data.
private final class TLSProbe: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var trust: SecTrust?
    private var tlsVersionRawValue: UInt16?
    private var cipherSuiteRawValue: UInt16?

    var serverTrust: SecTrust? {
        lock.lock()
        defer { lock.unlock() }
        return trust
    }

    var tlsVersionName: String? {
        lock.lock()
        defer { lock.unlock() }
        switch tlsVersionRawValue {
        case 0x0301: return "TLSv1.0"
        case 0x0302: return "TLSv1.1"
        case 0x0303: return "TLSv1.2"
        case 0x0304: return "TLSv1.3"
        default: return nil
        }
    }

    var cipherSuiteName: String? {
        lock.lock()
        defer { lock.unlock() }
        guard let cipherSuiteRawValue else { return nil }
        return Self.cipherSuiteNames[cipherSuiteRawValue]
            ?? String(format: "0x%04X", cipherSuiteRawValue)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let serverTrust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        lock.lock()
        trust = serverTrust
        lock.unlock()
        completionHandler(.useCredential, URLCredential(trust: serverTrust))
    }

    /// The certificate of the host that was typed, not of wherever it redirects to.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let transaction = metrics.transactionMetrics.last else { return }
        lock.lock()
        tlsVersionRawValue = transaction.negotiatedTLSProtocolVersion?.rawValue
        cipherSuiteRawValue = transaction.negotiatedTLSCipherSuite?.rawValue
        lock.unlock()
    }

    /// IANA names for the cipher suites a modern edge negotiates.
    private static let cipherSuiteNames: [UInt16: String] = [
        0x1301: "TLS_AES_128_GCM_SHA256",
        0x1302: "TLS_AES_256_GCM_SHA384",
        0x1303: "TLS_CHACHA20_POLY1305_SHA256",
        0xC02B: "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256",
        0xC02C: "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384",
        0xC02F: "TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256",
        0xC030: "TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384",
        0xCCA8: "TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256",
        0xCCA9: "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256"
    ]
}

// MARK: - Minimal DER reader

/// Just enough ASN.1 DER to walk a certificate: tag, length, content.
private struct DERReader {
    struct Element {
        let tag: UInt8
        let content: [UInt8]
    }

    let bytes: [UInt8]
    private var offset = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    func peekTag() -> UInt8? {
        offset < bytes.count ? bytes[offset] : nil
    }

    mutating func readTLV() -> Element? {
        guard offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        offset += 1
        var length = Int(bytes[offset])
        offset += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, offset + count <= bytes.count else { return nil }
            length = 0
            for _ in 0 ..< count {
                length = (length << 8) | Int(bytes[offset])
                offset += 1
            }
        }
        guard offset + length <= bytes.count else { return nil }
        let content = Array(bytes[offset ..< (offset + length)])
        offset += length
        return Element(tag: tag, content: content)
    }

    /// UTCTime (0x17, YYMMDDHHMMSSZ) or GeneralizedTime (0x18, YYYYMMDDHHMMSSZ).
    mutating func readTime() -> Date? {
        guard let element = readTLV(),
              let text = String(bytes: element.content, encoding: .ascii) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = element.tag == 0x17 ? "yyMMddHHmmss'Z'" : "yyyyMMddHHmmss'Z'"
        return formatter.date(from: text)
    }
}
