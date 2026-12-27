import Foundation

/// Factory for constructing authenticated Cloudflare API requests
/// Retrieves credentials securely from Keychain and attaches API BaseURL and auth headers
final class AuthenticatedRequestFactory: Sendable {
    static let shared = AuthenticatedRequestFactory()

    let baseURL = "https://api.cloudflare.com/client/v4"
    let serviceName = AppStorageKey.keychainService

    private init() {}

    /// Builds standard URLRequest with X-Auth-Email and X-Auth-Key authentication headers
    func createAuthenticatedRequest(
        path: String,
        queryItems: [URLQueryItem]? = nil,
        method: String = "GET",
        body: Data? = nil,
        contentType: String = "application/json"
    ) throws -> URLRequest {
        let email = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
        #if DEBUG
        if DemoMode.isEnabled {
            return try createExplicitAuthenticatedRequest(
                email: DemoMode.email,
                apiKey: DemoMode.placeholderKey,
                path: path,
                queryItems: queryItems,
                method: method,
                body: body,
                contentType: contentType
            )
        }
        #endif
        guard !email.isEmpty, let apiKey = KeychainHelper.standard.readString(service: serviceName, account: email) else {
            throw APIError.unauthorized
        }
        return try createExplicitAuthenticatedRequest(
            email: email,
            apiKey: apiKey,
            path: path,
            queryItems: queryItems,
            method: method,
            body: body,
            contentType: contentType
        )
    }

    /// Builds URLRequest with explicit credentials for authentication verification
    func createExplicitAuthenticatedRequest(
        email: String,
        apiKey: String,
        path: String,
        queryItems: [URLQueryItem]? = nil,
        method: String = "GET",
        body: Data? = nil,
        contentType: String = "application/json"
    ) throws -> URLRequest {
        guard !email.isEmpty, !apiKey.isEmpty,
              email.rangeOfCharacter(from: .controlCharacters) == nil,
              apiKey.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw APIError.unauthorized
        }

        // Paths are built by interpolating ids/names. A segment that is "." or
        // ".." (or carries a query/fragment/backslash) would silently retarget
        // the request — e.g. a KV key ".." turning DELETE .../values/.. into a
        // namespace delete after URL normalization. Reject instead of guessing.
        let pathOnly = path.hasPrefix("http") ? (URLComponents(string: path)?.path ?? path) : path
        guard !pathOnly.contains("?"), !pathOnly.contains("#"), !pathOnly.contains("\\"),
              pathOnly.rangeOfCharacter(from: .controlCharacters) == nil,
              !pathOnly.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
            throw APIError.invalidURL
        }

        // Percent-encode characters that cannot appear raw in a path (spaces,
        // non-ASCII names, …) instead of failing URL construction. Existing
        // %XX escapes (pre-encoded KV/R2 keys) and "/" separators are kept.
        let encodedPath = path.hasPrefix("http") ? path : Self.percentEncodedPath(path)
        let fullURLString = path.hasPrefix("http") ? path : "\(baseURL)\(encodedPath.hasPrefix("/") ? encodedPath : "/\(encodedPath)")"
        guard var components = URLComponents(string: fullURLString) else {
            throw APIError.invalidURL
        }
        // Never attach the Global API Key to a host other than the Cloudflare API,
        // to a non-standard port, or to a URL carrying userinfo.
        guard components.scheme?.lowercased() == "https",
              components.host?.lowercased() == "api.cloudflare.com",
              components.port == nil || components.port == 443,
              components.user == nil, components.password == nil,
              components.fragment == nil else {
            throw APIError.invalidURL
        }

        if let queryItems = queryItems, !queryItems.isEmpty {
            components.queryItems = queryItems
        }

        guard let url = components.url else {
            throw APIError.invalidURL
        }

        guard method.rangeOfCharacter(from: .controlCharacters) == nil,
              contentType.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if !contentType.isEmpty {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        request.setValue(email, forHTTPHeaderField: "X-Auth-Email")
        request.setValue(apiKey, forHTTPHeaderField: "X-Auth-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        return request
    }

    private static func percentEncodedPath(_ path: String) -> String {
        let unsafe: Set<Character> = [" ", "\"", "<", ">", "^", "`", "{", "|", "}"]
        var result = ""
        var index = path.startIndex
        while index < path.endIndex {
            let character = path[index]
            if character == "%" {
                // Keep a valid %XX escape; encode a bare %.
                let hexStart = path.index(after: index)
                if hexStart < path.endIndex {
                    let hexEnd = path.index(after: hexStart)
                    if hexEnd < path.endIndex,
                       path[hexStart].isHexDigit, path[hexEnd].isHexDigit {
                        result.append(contentsOf: path[index ... hexEnd])
                        index = path.index(after: hexEnd)
                        continue
                    }
                }
                result += "%25"
            } else if unsafe.contains(character) || !character.isASCII {
                for byte in String(character).utf8 {
                    result += String(format: "%%%02X", byte)
                }
            } else {
                result.append(character)
            }
            index = path.index(after: index)
        }
        return result
    }
}
