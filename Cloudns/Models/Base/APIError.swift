import Foundation

enum APIError: Error, LocalizedError, Sendable {
    case invalidURL
    case networkError(String)
    case unauthorized
    case invalidResponse
    case decodingError(String)
    case cloudflareError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return String(localized: "Invalid API URL.")
        case .networkError(let message):
            return String(localized: "Network Error: \(message)")
        case .unauthorized:
            return String(localized: "Authentication failed. Please check your email and Global API Key in Settings.")
        case .invalidResponse:
            return String(localized: "Invalid response from Cloudflare server.")
        case .decodingError:
            // User language, not the decoder's: the raw message stays in
            // `failureReason` for Details, never as the headline.
            return String(localized: "Cloudflare returned data the app couldn't read. Try again, or update the app.")
        case .cloudflareError(let message):
            return Self.localizedIfKnown(message)
        }
    }

    /// App-generated messages are keys in Localizable.xcstrings and get translated;
    /// raw Cloudflare messages have no entry and are shown unchanged.
    static func localizedIfKnown(_ message: String) -> String {
        Bundle.main.localizedString(forKey: message, value: message, table: nil)
    }

    var failureReason: String? {
        switch self {
        case .invalidURL:
            return String(localized: "The constructed URL was malformed or could not be parsed.")
        case .networkError(let message):
            return message
        case .unauthorized:
            return String(localized: "The email or Global API Key was rejected.")
        case .invalidResponse:
            return String(localized: "The server returned a non-standard HTTP status code or empty response body.")
        case .decodingError(let message):
            return message
        case .cloudflareError(let message):
            return Self.localizedIfKnown(message)
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .invalidURL:
            return String(localized: "Please check your endpoint settings and domain name format.")
        case .networkError:
            return String(localized: "Please check your network connection and try again.")
        case .unauthorized:
            return String(localized: "Please re-enter your email and Global API Key in Account Settings.")
        case .invalidResponse:
            return String(localized: "Please try again later or check Cloudflare Status.")
        case .decodingError:
            return String(localized: "Please check for app updates to support the latest Cloudflare API schema.")
        case .cloudflareError:
            return String(localized: "Please verify your input parameters and permissions.")
        }
    }

    /// HTTP failure as an `APIError`. A 401 is only "authentication failed" when Cloudflare's
    /// body says so (or says nothing): endpoints such as custom-hostname fallback origin answer
    /// 401 with a product error code (1456) for a feature that is not enabled, and reporting
    /// that as a bad Global API Key sends the user to fix credentials that are fine.
    static func httpError(data: Data, statusCode: Int, defaultMessage: String = "API Request Failed") -> APIError {
        let parsed = fromCloudflareResponse(data: data, statusCode: statusCode, defaultMessage: defaultMessage)
        guard statusCode == 401 else { return parsed }
        guard case .cloudflareError(let message) = parsed else { return .unauthorized }
        let lower = message.lowercased()
        let authCodes = ["(code 6003)", "(code 6103)", "(code 9103)", "(code 9106)", "(code 9109)", "(code 10000)"]
        if authCodes.contains(where: { lower.contains($0) })
            || lower.contains("authentication") || lower.contains("unauthorized")
            || lower.contains("x-auth") || lower.contains("api key") {
            return .unauthorized
        }
        return lower.contains("(code ") ? parsed : .unauthorized
    }

    static func fromCloudflareResponse(data: Data, statusCode: Int? = nil, defaultMessage: String = "API Request Failed") -> APIError {
        // `messages` is deliberately not modelled: Cloudflare returns it as an
        // array of {code, message, …} objects (like `errors`), and decoding it
        // as [String] failed the whole envelope whenever it was non-empty,
        // discarding the structured error codes.
        struct CFErrorResponse: Codable, Sendable {
            struct ErrorItem: Codable, Sendable {
                let code: Int?
                let message: String?

                enum CodingKeys: String, CodingKey { case code, message }

                init(from decoder: Decoder) throws {
                    let container = try decoder.container(keyedBy: CodingKeys.self)
                    // A few endpoints report the code as a string.
                    if let value = try? container.decodeIfPresent(Int.self, forKey: .code) {
                        code = value
                    } else if let text = try? container.decodeIfPresent(String.self, forKey: .code) {
                        code = Int(text)
                    } else {
                        code = nil
                    }
                    message = try container.decodeIfPresent(String.self, forKey: .message)
                }
            }

            let errors: [ErrorItem]?
        }

        if let decoded = try? JSONDecoder().decode(CFErrorResponse.self, from: data),
           let errors = decoded.errors, !errors.isEmpty {
            let messages = errors.compactMap { err -> String? in
                guard let msg = err.message, !msg.isEmpty else { return nil }
                if let code = err.code {
                    return "\(msg) (Code \(code))"
                }
                return msg
            }
            if !messages.isEmpty {
                return .cloudflareError(messages.joined(separator: "\n"))
            }
        }

        if let bodyString = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !bodyString.isEmpty {
            // Check if response is HTML
            if bodyString.hasPrefix("<!DOCTYPE") || bodyString.lowercased().contains("<html") {
                if let status = statusCode {
                    return .cloudflareError(String(localized: "Cloudflare Gateway Error (HTTP \(status))"))
                } else if bodyString.contains("<title>") && bodyString.contains("</title>") {
                    if let start = bodyString.range(of: "<title>"),
                       let end = bodyString.range(of: "</title>", range: start.upperBound ..< bodyString.endIndex) {
                        let title = String(bodyString[start.upperBound ..< end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !title.isEmpty {
                            return .cloudflareError(title)
                        }
                    }
                }
                return .cloudflareError(defaultMessage)
            }

            // Clean up if short text
            if bodyString.count <= 250 {
                return .cloudflareError(bodyString)
            } else {
                return .cloudflareError(String(bodyString.prefix(250)) + "...")
            }
        }

        if let status = statusCode {
            return .cloudflareError("\(defaultMessage) (HTTP \(status))")
        }
        return .cloudflareError(defaultMessage)
    }

    static func formatCloudflareError(_ rawMessage: String) -> String {
        guard let data = rawMessage.data(using: .utf8) else {
            if rawMessage.hasPrefix("<!DOCTYPE") || rawMessage.lowercased().contains("<html") {
                return "Cloudflare Gateway Error"
            }
            return rawMessage
        }

        // `messages` is deliberately not modelled: Cloudflare returns it as an
        // array of {code, message, …} objects (like `errors`), and decoding it
        // as [String] failed the whole envelope whenever it was non-empty,
        // discarding the structured error codes.
        struct CFErrorResponse: Codable, Sendable {
            struct ErrorItem: Codable, Sendable {
                let code: Int?
                let message: String?

                enum CodingKeys: String, CodingKey { case code, message }

                init(from decoder: Decoder) throws {
                    let container = try decoder.container(keyedBy: CodingKeys.self)
                    // A few endpoints report the code as a string.
                    if let value = try? container.decodeIfPresent(Int.self, forKey: .code) {
                        code = value
                    } else if let text = try? container.decodeIfPresent(String.self, forKey: .code) {
                        code = Int(text)
                    } else {
                        code = nil
                    }
                    message = try container.decodeIfPresent(String.self, forKey: .message)
                }
            }

            let errors: [ErrorItem]?
        }

        if let decoded = try? JSONDecoder().decode(CFErrorResponse.self, from: data),
           let errors = decoded.errors, !errors.isEmpty {
            let messages = errors.compactMap { err -> String? in
                guard let msg = err.message, !msg.isEmpty else { return nil }
                if let code = err.code {
                    return "\(msg) (Code \(code))"
                }
                return msg
            }
            if !messages.isEmpty {
                return messages.joined(separator: "\n")
            }
        }

        if rawMessage.hasPrefix("<!DOCTYPE") || rawMessage.lowercased().contains("<html") {
            return "Cloudflare Gateway Error"
        }

        return rawMessage
    }
}
