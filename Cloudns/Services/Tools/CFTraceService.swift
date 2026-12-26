import Foundation

/// Cloudflare `/cdn-cgi/trace` diagnostics for a host.
protocol CFTraceServiceProtocol: Sendable {
    func getCFTrace(host: String) async throws -> [HTTPHeaderItem]
}

final class CFTraceService: CFTraceServiceProtocol {
    static let shared = CFTraceService()

    private init() {}

    func getCFTrace(host: String) async throws -> [HTTPHeaderItem] {
        let cleanHost = DiagnosticInput.host(from: host)
        guard !cleanHost.isEmpty else { throw APIError.invalidURL }
        var components = URLComponents()
        components.scheme = "https"
        components.host = cleanHost
        components.path = "/cdn-cgi/trace"
        guard let url = components.url else { throw APIError.invalidURL }

        let (data, response) = try await DiagnosticSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode),
              let body = String(data: data, encoding: .utf8) else {
            throw APIError.cloudflareError("Failed to fetch /cdn-cgi/trace")
        }

        let items = body.components(separatedBy: "\n").compactMap { line -> HTTPHeaderItem? in
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            return key.isEmpty ? nil : HTTPHeaderItem(key: key, value: value)
        }
        // A host that is not behind Cloudflare answers with a web page, not trace fields;
        // report that instead of showing an empty result.
        guard items.contains(where: { $0.key == "colo" }) else {
            throw APIError.cloudflareError("Failed to fetch /cdn-cgi/trace")
        }
        return items
    }
}
