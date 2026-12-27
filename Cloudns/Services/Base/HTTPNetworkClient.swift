import Foundation

/// High-performance HTTP network client infrastructure
/// Handles URLSession configuration, 15s timeout control, connection pooling, and response parsing
final class HTTPNetworkClient: Sendable {
    static let shared = HTTPNetworkClient()

    private let session: URLSession
    private let maxRetries: Int

    init(session: URLSession? = nil, maxRetries: Int = 3) {
        self.maxRetries = maxRetries
        if let session = session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            // 15-second strict timeout to prevent deadlock on slow/unstable networks
            config.timeoutIntervalForRequest = 15.0
            config.timeoutIntervalForResource = 30.0
            config.waitsForConnectivity = false
            config.httpMaximumConnectionsPerHost = 8
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            #if DEBUG
            if DemoMode.isEnabled {
                config.protocolClasses = [DemoGapURLProtocol.self, DemoURLProtocol.self] + (config.protocolClasses ?? [])
            }
            #endif
            self.session = URLSession(configuration: config, delegate: AuthRedirectGuard.shared, delegateQueue: nil)
        }
    }

    /// Executes generic API request and decodes CloudflareResponse with automatic HTTP 429 retry backoff
    func performRequest<T: Codable & Sendable>(_ request: URLRequest) async throws -> (T?, ResultInfo?) {
        let (data, httpResponse) = try await executeWithResilience(request)

        if httpResponse.statusCode == 401 {
            throw APIError.httpError(data: data, statusCode: 401)
        }

        do {
            let decoded = try JSONDecoder().decode(CloudflareResponse<T>.self, from: data)
            // A non-2xx status is a failure even if the body claims success.
            if decoded.success, (200 ... 299).contains(httpResponse.statusCode) {
                return (decoded.result, decoded.resultInfo)
            } else {
                throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: String(localized: "Unknown Cloudflare API Error (HTTP \(httpResponse.statusCode))"))
            }
        } catch let decodeError as DecodingError {
            if !(200 ... 299).contains(httpResponse.statusCode) {
                throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
            }
            throw APIError.decodingError(decodeError.localizedDescription)
        } catch let apiError as APIError {
            throw apiError
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
    }

    /// Executes a write whose result the caller discards. Only the HTTP status
    /// and the envelope `success` flag are validated; the `result` shape is
    /// ignored, so a successful write whose result is an array, a string, or an
    /// object without a string `id` is not reported as a decoding failure
    /// (which invited repeating a create/delete that had already happened).
    func performVoidRequest(_ request: URLRequest) async throws {
        let (data, httpResponse) = try await executeWithResilience(request)
        if httpResponse.statusCode == 401 {
            throw APIError.httpError(data: data, statusCode: 401)
        }
        struct Envelope: Decodable { let success: Bool? }
        let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        if (200 ... 299).contains(httpResponse.statusCode), envelope?.success != false {
            return
        }
        throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
    }

    /// Executes API request returning raw Data with automatic HTTP 429 retry backoff
    public func performDataRequest(_ request: URLRequest) async throws -> Data {
        let (data, httpResponse) = try await executeWithResilience(request)
        if httpResponse.statusCode == 401 {
            throw APIError.httpError(data: data, statusCode: 401)
        }
        guard (200 ... 299).contains(httpResponse.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: httpResponse.statusCode, defaultMessage: "HTTP \(httpResponse.statusCode)")
        }
        return data
    }

    /// Executes raw HTTP request returning (Data, HTTPURLResponse) with automatic HTTP 429 retry backoff
    public func performRawRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        return try await executeWithResilience(request)
    }

    /// Uploads a file on the authenticated session (same redirect guard and
    /// timeouts as every other request; `URLSession.shared` has neither).
    public func performUpload(_ request: URLRequest, fromFile fileURL: URL) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.upload(for: request, fromFile: fileURL)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.invalidResponse
            }
            return (data, httpResponse)
        } catch let apiError as APIError {
            throw apiError
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw APIError.networkError(error.localizedDescription)
        }
    }

    /// Resilient execution core: intercepts HTTP 429 and performs exponential jittered backoff based on Retry-After
    private func executeWithResilience(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var currentAttempt = 0

        while true {
            try Task.checkCancellation()
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }
                throw APIError.networkError(error.localizedDescription)
            }

            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.invalidResponse
            }

            // Check HTTP 429 (Rate Limit)
            if httpResponse.statusCode == 429 && currentAttempt < maxRetries {
                currentAttempt += 1
                let retryDelay: TimeInterval
                if let retryAfterHeader = httpResponse.value(forHTTPHeaderField: "Retry-After"),
                   let seconds = Self.retryAfterSeconds(retryAfterHeader), seconds > 0 {
                    retryDelay = min(seconds, 10.0) // Max retry delay: 10s
                } else {
                    // Exponential Backoff with Jitter: 2^attempt * 0.5 + jitter (0.1 ~ 0.5s)
                    let base = pow(2.0, Double(currentAttempt)) * 0.5
                    let jitter = Double.random(in: 0.1 ... 0.5)
                    retryDelay = min(base + jitter, 10.0)
                }

                try await Task.sleep(nanoseconds: UInt64(retryDelay * 1_000_000_000))
                continue
            }

            return (data, httpResponse)
        }
    }

    /// `Retry-After` as delta-seconds or as an HTTP-date.
    private static func retryAfterSeconds(_ header: String) -> TimeInterval? {
        if let seconds = TimeInterval(header.trimmingCharacters(in: .whitespaces)) {
            return seconds
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard let date = formatter.date(from: header) else { return nil }
        return date.timeIntervalSinceNow
    }
}

/// Escapes a value for interpolation into a GraphQL string literal, so an id
/// or script name containing a quote/backslash cannot break out of the filter.
enum GraphQLLiteral {
    static func escaped(_ value: String) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }
}

/// URLSession only strips `Authorization` on a cross-host redirect; the custom
/// `X-Auth-Email` / `X-Auth-Key` headers would be forwarded as-is. Strip every
/// credential header when a redirect leaves the original host or downgrades
/// from https, so the Global API Key can never leak to a redirect target.
private final class AuthRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = AuthRedirectGuard()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let original = task.originalRequest?.url
        let target = request.url
        let sameHost = original?.host?.lowercased() == target?.host?.lowercased()
        let downgrade = original?.scheme?.lowercased() == "https" && target?.scheme?.lowercased() != "https"
        guard !sameHost || downgrade else {
            completionHandler(request)
            return
        }
        var stripped = request
        for field in ["X-Auth-Email", "X-Auth-Key", "Authorization", "Cookie"] {
            stripped.setValue(nil, forHTTPHeaderField: field)
        }
        completionHandler(stripped)
    }
}
