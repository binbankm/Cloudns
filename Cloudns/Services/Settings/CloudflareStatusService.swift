import Foundation

protocol CloudflareStatusServiceProtocol: Sendable {
    func fetchCloudflareStatus() async throws -> CFStatusSummary
}

final class CloudflareStatusService: CloudflareStatusServiceProtocol {
    static let shared = CloudflareStatusService()

    private init() {}

    func fetchCloudflareStatus() async throws -> CFStatusSummary {
        #if DEBUG
        // Demo mode (screenshots) must not depend on live incidents.
        if DemoMode.isEnabled {
            return CFStatusSummary(status: CFOverallStatus(indicator: "none", description: "All Systems Operational"), components: [], incidents: [])
        }
        #endif
        guard let url = URL(string: "https://www.cloudflarestatus.com/api/v2/summary.json") else {
            throw APIError.invalidURL
        }
        let (data, response) = try await DiagnosticSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw APIError.invalidResponse
        }
        let summary = try JSONDecoder().decode(CFStatusSummary.self, from: data)
        return summary
    }
}
