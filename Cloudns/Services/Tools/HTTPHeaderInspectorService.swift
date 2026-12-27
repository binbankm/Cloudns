import Foundation

/// HTTP response inspection: status, headers, cache state and the negotiated protocol.
protocol HTTPHeaderInspectorServiceProtocol: Sendable {
    func inspectHTTPHeaders(urlString: String, method: String) async throws -> HTTPInspectionResult
}

final class HTTPHeaderInspectorService: HTTPHeaderInspectorServiceProtocol {
    static let shared = HTTPHeaderInspectorService()

    private init() {}

    func inspectHTTPHeaders(urlString: String, method: String) async throws -> HTTPInspectionResult {
        guard let url = DiagnosticInput.url(from: urlString) else {
            throw APIError.invalidURL
        }

        // Inspection is read-only: never let a typed method become a write.
        let normalizedMethod = method.uppercased()
        guard ["GET", "HEAD", "OPTIONS"].contains(normalizedMethod) else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = normalizedMethod
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let metrics = MetricsProbe()
        let session = DiagnosticSession.make(delegate: metrics)
        defer { session.invalidateAndCancel() }

        let start = CFAbsoluteTimeGetCurrent()
        let response: URLResponse
        var body = Data()
        if normalizedMethod == "GET" {
            // Stream the body and stop after a preview cap: inspecting headers must not
            // download a whole file just because the user picked GET.
            let (bytes, streamedResponse) = try await session.bytes(for: request)
            response = streamedResponse
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 65536 { break }
            }
            // Breaking out cancels the task; its metrics (negotiated protocol)
            // are delivered right after, so give them a brief chance to land
            // before the session is invalidated below.
            if metrics.networkProtocolName == nil {
                for _ in 0 ..< 30 where metrics.networkProtocolName == nil {
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
            }
        } else {
            // HEAD/OPTIONS carry no body; waiting for completion also delivers the metrics.
            let (_, completedResponse) = try await session.data(for: request)
            response = completedResponse
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.cloudflareError("Invalid HTTP response received.")
        }
        let durationMs = (CFAbsoluteTimeGetCurrent() - start) * 1000

        let headerItems = httpResponse.allHeaderFields
            .map { HTTPHeaderItem(key: "\($0.key)", value: "\($0.value)") }
            .sorted { $0.key.lowercased() < $1.key.lowercased() }
        let altSvc = httpResponse.value(forHTTPHeaderField: "alt-svc") ?? ""

        return HTTPInspectionResult(
            url: httpResponse.url?.absoluteString ?? url.absoluteString,
            statusCode: httpResponse.statusCode,
            statusText: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode),
            headers: headerItems,
            cfRay: httpResponse.value(forHTTPHeaderField: "cf-ray"),
            cfCacheStatus: httpResponse.value(forHTTPHeaderField: "cf-cache-status"),
            server: httpResponse.value(forHTTPHeaderField: "server"),
            durationMs: durationMs,
            contentEncoding: httpResponse.value(forHTTPHeaderField: "content-encoding"),
            contentType: httpResponse.value(forHTTPHeaderField: "content-type"),
            httpVersion: metrics.networkProtocolName,
            // Alt-Svc protocol ids are comma-separated `h3=":443"` entries; a bare
            // substring would also match unrelated values containing "h3".
            isHTTP3Supported: altSvc.split(separator: ",").contains { entry in
                let protocolId = String(entry).trimmingCharacters(in: .whitespaces)
                return protocolId.hasPrefix("h3=") || protocolId.hasPrefix("h3-")
            },
            responseBody: body.isEmpty ? nil : String(data: body, encoding: .utf8)
        )
    }
}

/// Captures the negotiated protocol name (`h2`, `h3`, `http/1.1`) from the task metrics.
private final class MetricsProbe: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var protocolName: String?

    var networkProtocolName: String? {
        lock.lock()
        defer { lock.unlock() }
        return protocolName
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        lock.lock()
        protocolName = metrics.transactionMetrics.last?.networkProtocolName
        lock.unlock()
    }
}
