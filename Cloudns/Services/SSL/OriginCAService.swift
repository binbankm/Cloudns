import Foundation

/// Origin CA certificates (account-scoped endpoints, filtered by zone).
/// Docs: GET /certificates?zone_id=, POST /certificates, DELETE /certificates/{certificate_id}.
protocol OriginCAServiceProtocol: Sendable {
    func list(zoneId: String) async throws -> [OriginCACertificate]
    func create(body: [String: Any]) async throws -> OriginCACertificate
    func revoke(id: String) async throws
}

final class OriginCAService: OriginCAServiceProtocol {
    static let shared = OriginCAService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func list(zoneId: String) async throws -> [OriginCACertificate] {
        let request = try factory.createAuthenticatedRequest(
            path: "certificates",
            queryItems: [URLQueryItem(name: "zone_id", value: zoneId)]
        )
        let (certs, _): ([OriginCACertificate]?, ResultInfo?) = try await client.performRequest(request)
        return certs ?? []
    }

    func create(body: [String: Any]) async throws -> OriginCACertificate {
        let data = try JSONSerialization.data(withJSONObject: body)
        let request = try factory.createAuthenticatedRequest(path: "certificates", method: "POST", body: data)
        let (cert, _): (OriginCACertificate?, ResultInfo?) = try await client.performRequest(request)
        guard let cert else { throw APIError.cloudflareError("Failed to create the origin certificate.") }
        return cert
    }

    func revoke(id: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "certificates/\(id)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}
