import Foundation

/// Edge latency: consecutive `HEAD` probes to the URL as typed (a bare host gets `https://`),
/// with average, spread, jitter and loss over the rounds that answered.
protocol EdgeLatencyServiceProtocol: Sendable {
    func performEdgeLatencyTest(host: String, rounds: Int) async throws -> EdgeLatencyResult
}

final class EdgeLatencyService: EdgeLatencyServiceProtocol {
    static let shared = EdgeLatencyService()

    private init() {}

    func performEdgeLatencyTest(host: String, rounds: Int) async throws -> EdgeLatencyResult {
        guard let url = DiagnosticInput.url(from: host) else {
            throw APIError.invalidURL
        }
        let roundCount = min(20, max(1, rounds))

        var pings: [EdgeLatencyPing] = []
        var serverHeader: String?
        var isCloudflare = false

        for round in 1 ... roundCount {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"

            let start = CFAbsoluteTimeGetCurrent()
            do {
                let (_, response) = try await DiagnosticSession.shared.data(for: request)
                let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
                if let http = response as? HTTPURLResponse {
                    serverHeader = http.value(forHTTPHeaderField: "server") ?? serverHeader
                    isCloudflare = (serverHeader?.lowercased().contains("cloudflare") ?? false)
                        || http.value(forHTTPHeaderField: "cf-ray") != nil
                    pings.append(EdgeLatencyPing(id: round, latencyMs: elapsed, httpStatus: http.statusCode))
                } else {
                    pings.append(EdgeLatencyPing(id: round, latencyMs: 0, httpStatus: 0))
                }
            } catch {
                // A cancelled test is not a failed probe, and must not keep probing.
                if Task.isCancelled { throw CancellationError() }
                pings.append(EdgeLatencyPing(id: round, latencyMs: 0, httpStatus: 0))
            }

            if round < roundCount {
                try await Task.sleep(nanoseconds: 120_000_000)
            }
        }

        let answered = pings.filter(\.isSuccess)
        guard !answered.isEmpty else {
            throw APIError.cloudflareError("All latency pings timed out.")
        }

        let latencies = answered.map(\.latencyMs)
        // Jitter over consecutive answered rounds in probe order.
        let jitterMs = latencies.count > 1
            ? zip(latencies, latencies.dropFirst()).map { abs($0 - $1) }.reduce(0, +) / Double(latencies.count - 1)
            : 0

        return EdgeLatencyResult(
            pings: pings,
            minMs: latencies.min() ?? 0,
            maxMs: latencies.max() ?? 0,
            avgMs: latencies.reduce(0, +) / Double(latencies.count),
            jitterMs: jitterMs,
            packetLossPercent: Double(roundCount - answered.count) / Double(roundCount) * 100,
            serverHeader: serverHeader,
            isCloudflareEdge: isCloudflare
        )
    }
}
