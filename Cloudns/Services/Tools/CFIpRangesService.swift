import Foundation

/// Cloudflare's published IP ranges. The `/ips` endpoint is public, so the tool works signed
/// out and never sends the account credentials for it.
protocol CFIpRangesServiceProtocol: Sendable {
    func getCloudflareIPs() async throws -> (ipv4: [String], ipv6: [String])
}

final class CFIpRangesService: CFIpRangesServiceProtocol {
    static let shared = CFIpRangesService()

    private init() {}

    func getCloudflareIPs() async throws -> (ipv4: [String], ipv6: [String]) {
        guard let url = URL(string: "https://api.cloudflare.com/client/v4/ips") else {
            throw APIError.invalidURL
        }
        let (data, response) = try await DiagnosticSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw APIError.invalidResponse
        }
        struct IPsResponse: Decodable {
            struct Result: Decodable {
                let ipv4Cidrs: [String]?
                let ipv6Cidrs: [String]?

                enum CodingKeys: String, CodingKey {
                    case ipv4Cidrs = "ipv4_cidrs"
                    case ipv6Cidrs = "ipv6_cidrs"
                }
            }

            let success: Bool
            let result: Result?
        }
        let decoded = try JSONDecoder().decode(IPsResponse.self, from: data)
        let ipv4 = decoded.result?.ipv4Cidrs ?? []
        let ipv6 = decoded.result?.ipv6Cidrs ?? []
        // An empty answer is a failure, not a successful "no ranges" state.
        guard decoded.success, !ipv4.isEmpty || !ipv6.isEmpty else {
            throw APIError.invalidResponse
        }
        return (ipv4, ipv6)
    }
}
