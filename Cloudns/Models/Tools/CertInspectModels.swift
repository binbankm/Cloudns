import Foundation

// MARK: - SSL & TLS Certificate Diagnostic Models

/// What a host actually presented during the TLS handshake. Every field is read from the
/// presented certificate chain or the negotiated connection; anything that could not be read
/// stays `nil`/empty instead of being guessed.
public struct SSLCertDetails: Identifiable, Equatable, Sendable {
    /// Whether the presented chain actually validates for this host under the system
    /// trust store and the SSL hostname policy. The inspector accepts any certificate
    /// during the handshake so it can display it; this verdict is computed separately
    /// and is the only thing allowed to turn the result green.
    public enum TrustStatus: Equatable, Sendable {
        case trusted
        case untrusted
        case unknown
    }

    public var id: String { host }
    /// Host that was inspected.
    public let host: String
    /// Leaf certificate common name, when it has one.
    public let commonName: String?
    /// Subject of the next certificate in the chain (the leaf's issuer), when presented.
    public let issuer: String?
    /// Leaf serial number as hex, when readable.
    public let serialNumber: String?
    /// Presented chain, leaf first.
    public let chainNames: [String]
    public let validFrom: Date?
    public let validUntil: Date?
    /// DNS subject alternative names of the leaf.
    public let sans: [String]
    /// Negotiated TLS version (`TLSv1.3`), from the connection metrics.
    public let protocolNegotiated: String?
    /// Negotiated cipher suite name (or its IANA code when unnamed).
    public let cipherSuite: String?
    /// Leaf public key, e.g. `ECDSA 256 bits (P-256)` / `RSA 2048 bits`.
    public let keyTypeAndBits: String?
    /// The response carried Cloudflare edge headers (`server: cloudflare` / `cf-ray`).
    public let isCloudflareEdge: Bool
    /// System trust verdict for the presented chain and this host. Defaults to
    /// `.unknown`, never `.trusted`, when no evaluation ran.
    public let trustStatus: TrustStatus
    /// Why evaluation failed (expired, self-signed, hostname mismatch, …), when known.
    public let trustFailureReason: String?

    public init(
        host: String,
        commonName: String? = nil,
        issuer: String? = nil,
        serialNumber: String? = nil,
        chainNames: [String] = [],
        validFrom: Date? = nil,
        validUntil: Date? = nil,
        sans: [String] = [],
        protocolNegotiated: String? = nil,
        cipherSuite: String? = nil,
        keyTypeAndBits: String? = nil,
        isCloudflareEdge: Bool = false,
        trustStatus: TrustStatus = .unknown,
        trustFailureReason: String? = nil
    ) {
        self.host = host
        self.commonName = commonName
        self.issuer = issuer
        self.serialNumber = serialNumber
        self.chainNames = chainNames
        self.validFrom = validFrom
        self.validUntil = validUntil
        self.sans = sans
        self.protocolNegotiated = protocolNegotiated
        self.cipherSuite = cipherSuite
        self.keyTypeAndBits = keyTypeAndBits
        self.isCloudflareEdge = isCloudflareEdge
        self.trustStatus = trustStatus
        self.trustFailureReason = trustFailureReason
    }

    /// Whole days until expiry (negative once expired), `nil` when the expiry could not be read.
    public var validityDaysRemaining: Int? {
        guard let validUntil else { return nil }
        return Int(ceil(validUntil.timeIntervalSinceNow / 86400))
    }

    public var isExpired: Bool {
        guard let validUntil else { return false }
        return validUntil < Date()
    }

    public var isNotYetValid: Bool {
        guard let validFrom else { return false }
        return validFrom > Date()
    }
}
