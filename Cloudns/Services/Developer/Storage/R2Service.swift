import Foundation

protocol R2ServiceProtocol: Sendable {
    func getR2Buckets(accountId: String) async throws -> [R2Bucket]
    func listR2Buckets(accountId: String) async throws -> [R2Bucket]
    func createR2Bucket(accountId: String, name: String, locationHint: String?) async throws -> R2Bucket
    func deleteR2Bucket(accountId: String, bucketName: String) async throws
    func getR2Objects(accountId: String, bucketName: String) async throws -> [R2Object]
    func listR2Objects(accountId: String, bucketName: String, prefix: String?, cursor: String?) async throws -> (objects: [R2Object], cursor: String?, isTruncated: Bool)
    func putR2Object(accountId: String, bucketName: String, objectKey: String, data: Data, contentType: String) async throws
    func uploadR2ObjectFromFile(accountId: String, bucketName: String, objectKey: String, fileURL: URL, contentType: String) async throws
    func deleteR2Object(accountId: String, bucketName: String, objectKey: String) async throws
    func getR2ManagedDomain(accountId: String, bucketName: String) async throws -> R2ManagedDomain
    func setR2ManagedDomain(accountId: String, bucketName: String, enabled: Bool) async throws
    func getR2CustomDomains(accountId: String, bucketName: String) async throws -> [R2CustomDomain]
    func deleteR2CustomDomain(accountId: String, bucketName: String, domain: String) async throws
    func getR2CORS(accountId: String, bucketName: String) async throws -> [R2CORSRule]
    func putR2CORS(accountId: String, bucketName: String, rules: [R2CORSRule]) async throws
    func deleteR2CORS(accountId: String, bucketName: String) async throws
    func attachR2CustomDomain(accountId: String, bucketName: String, draft: R2CustomDomainDraft) async throws
    func updateR2CustomDomain(accountId: String, bucketName: String, domain: String, enabled: Bool?, minTLS: String?) async throws
    func getR2Lifecycle(accountId: String, bucketName: String) async throws -> [R2LifecycleRuleDraft]
    func putR2Lifecycle(accountId: String, bucketName: String, rules: [R2LifecycleRuleDraft]) async throws
}

final class R2Service: R2ServiceProtocol {
    static let shared = R2Service()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    /// Object keys may contain slashes for path-like keys, and the API
    /// requires them sent literally, never as `%2F`; everything else
    /// reserved is percent-encoded. Dots are unreserved and stay literal.
    private static let safeKeyCharSet: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "?#[]@!$&'()*+,;=%")
        return set
    }()

    /// Documented maximum size for the object upload endpoint.
    static let maxUploadBytes = 300_000_000

    private init() {}

    func getR2Buckets(accountId: String) async throws -> [R2Bucket] {
        try await listR2Buckets(accountId: accountId)
    }

    func listR2Buckets(accountId: String) async throws -> [R2Bucket] {
        // Cursor-paginated; the default page is only 20 buckets.
        var all: [R2Bucket] = []
        var cursor: String?
        var seenCursors: Set<String> = []
        var pages = 0
        repeat {
            var items = [URLQueryItem(name: "per_page", value: "1000")]
            if let cursor {
                items.append(URLQueryItem(name: "cursor", value: cursor))
            }
            let request = try factory.createAuthenticatedRequest(
                path: "accounts/\(accountId)/r2/buckets", queryItems: items)
            let rawData = try await client.performDataRequest(request)
            pages += 1

            struct Envelope: Codable {
                let success: Bool?
                let resultInfo: ResultInfo?
                enum CodingKeys: String, CodingKey {
                    case success
                    case resultInfo = "result_info"
                }
            }
            let envelope = try? JSONDecoder().decode(Envelope.self, from: rawData)
            if envelope?.success == false {
                throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read buckets")
            }

            // 1. { "result": { "buckets": […] }, "success": true }
            struct ResWithBuckets: Codable {
                let result: BucketsContainer?
                struct BucketsContainer: Codable {
                    let buckets: [R2Bucket]?
                }
            }
            // 2. { "result": [R2Bucket], "success": true }
            struct ResWithArray: Codable {
                let result: [R2Bucket]?
            }
            // 3. { "buckets": [R2Bucket] }
            struct DirectBuckets: Codable {
                let buckets: [R2Bucket]?
            }
            let buckets: [R2Bucket]?
            if let decoded = try? JSONDecoder().decode(ResWithBuckets.self, from: rawData),
               let value = decoded.result?.buckets {
                buckets = value
            } else if let decoded = try? JSONDecoder().decode(ResWithArray.self, from: rawData),
                      let value = decoded.result {
                buckets = value
            } else if let decoded = try? JSONDecoder().decode(DirectBuckets.self, from: rawData),
                      let value = decoded.buckets {
                buckets = value
            } else {
                buckets = nil
            }
            guard let buckets else {
                throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read buckets")
            }
            all.append(contentsOf: buckets)

            guard let next = envelope?.resultInfo?.cursor, !next.isEmpty else { return all }
            guard seenCursors.insert(next).inserted else { throw APIError.invalidResponse }
            cursor = next
        } while pages < PaginatedFetch.defaultMaxPages
        throw APIError.cloudflareError("This list has too many items to load completely. Narrow it down and try again.")
    }

    func createR2Bucket(accountId: String, name: String, locationHint: String? = nil) async throws -> R2Bucket {
        var payload: [String: Any] = ["name": name]
        if let loc = locationHint, !loc.isEmpty { payload["locationHint"] = loc }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets", method: "POST", body: data)
        let (bucket, _): (R2Bucket?, ResultInfo?) = try await client.performRequest(request)
        guard let b = bucket else { throw APIError.cloudflareError("Failed to create R2 bucket") }
        return b
    }

    func deleteR2Bucket(accountId: String, bucketName: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    /// Upper bound for automatic cursor paging (1,000 objects per page).
    private static let maxObjectPages = 50

    func getR2Objects(accountId: String, bucketName: String) async throws -> [R2Object] {
        // The list endpoint returns at most one page per call; follow `result_info.cursor`
        // while `is_truncated` is true so buckets with many objects are listed completely.
        var all: [R2Object] = []
        var cursor: String?
        var seenCursors: Set<String> = []
        var pages = 0
        repeat {
            let res = try await listR2Objects(accountId: accountId, bucketName: bucketName, prefix: nil, cursor: cursor)
            all.append(contentsOf: res.objects)
            pages += 1
            guard res.isTruncated else { return all }
            guard let next = res.cursor, !next.isEmpty, seenCursors.insert(next).inserted else {
                throw APIError.invalidResponse
            }
            cursor = next
        } while pages < Self.maxObjectPages
        throw APIError.cloudflareError("This list has too many items to load completely. Narrow it down and try again.")
    }

    func listR2Objects(accountId: String, bucketName: String, prefix: String? = nil, cursor: String? = nil) async throws -> (objects: [R2Object], cursor: String?, isTruncated: Bool) {
        var queryItems: [URLQueryItem] = []
        if let p = prefix, !p.isEmpty {
            queryItems.append(URLQueryItem(name: "prefix", value: p))
        }
        if let c = cursor, !c.isEmpty {
            queryItems.append(URLQueryItem(name: "cursor", value: c))
        }
        queryItems.append(URLQueryItem(name: "per_page", value: "1000"))
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/objects", queryItems: queryItems)
        let rawData = try await client.performDataRequest(request)
        struct SuccessEnvelope: Codable { let success: Bool? }
        if (try? JSONDecoder().decode(SuccessEnvelope.self, from: rawData))?.success == false {
            throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read objects")
        }

        // Strategy 1: { "result": { "objects": […], "cursor": "...", "truncated": false } }
        struct R2WrappedResult: Codable {
            let result: R2ObjectsListRes?
            struct R2ObjectsListRes: Codable {
                let objects: [R2Object]?
                let cursor: String?
                let truncated: Bool?
            }
        }
        if let wrapped = try? JSONDecoder().decode(R2WrappedResult.self, from: rawData), let res = wrapped.result {
            return (res.objects ?? [], res.cursor, res.truncated ?? false)
        }

        // Strategy 2 (documented shape): { "result": [R2Object], "result_info": { "cursor": "...", "is_truncated": true } }
        struct R2ArrayResult: Codable {
            let result: [R2Object]?
            let result_info: R2ListInfo?
            struct R2ListInfo: Codable {
                let cursor: String?
                let is_truncated: Bool?
            }
        }
        if let arrayWrapped = try? JSONDecoder().decode(R2ArrayResult.self, from: rawData), let objects = arrayWrapped.result {
            return (objects, arrayWrapped.result_info?.cursor, arrayWrapped.result_info?.is_truncated ?? false)
        }

        // Strategy 3: { "objects": [R2Object], "cursor": "...", "truncated": false }
        struct R2DirectObjects: Codable {
            let objects: [R2Object]?
            let cursor: String?
            let truncated: Bool?
        }
        if let direct = try? JSONDecoder().decode(R2DirectObjects.self, from: rawData),
           let objects = direct.objects {
            return (objects, direct.cursor, direct.truncated ?? false)
        }

        // Strategy 4: Direct array [R2Object]
        if let directList = try? JSONDecoder().decode([R2Object].self, from: rawData) {
            return (directList, nil, false)
        }

        throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read objects")
    }

    func putR2Object(accountId: String, bucketName: String, objectKey: String, data: Data, contentType: String = "application/octet-stream") async throws {
        guard data.count <= Self.maxUploadBytes else {
            throw APIError.cloudflareError(String(localized: "This file is larger than the 300 MB upload limit."))
        }
        let encodedKey = objectKey.addingPercentEncoding(withAllowedCharacters: Self.safeKeyCharSet) ?? objectKey
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/r2/buckets/\(bucketName)/objects/\(encodedKey)",
            method: "PUT", body: data, contentType: Self.resolvedContentType(contentType))
        try await client.performVoidRequest(request)
    }

    private static func resolvedContentType(_ contentType: String) -> String {
        let trimmed = contentType.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "application/octet-stream" : trimmed
    }

    func uploadR2ObjectFromFile(accountId: String, bucketName: String, objectKey: String, fileURL: URL, contentType: String = "application/octet-stream") async throws {
        // Streamed from disk by URLSession, so large files are not loaded
        // into memory; only the documented endpoint limit is checked here.
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        if let size = attributes?[.size] as? NSNumber, size.int64Value > Int64(Self.maxUploadBytes) {
            throw APIError.cloudflareError(String(localized: "This file is larger than the 300 MB upload limit."))
        }
        let encodedKey = objectKey.addingPercentEncoding(withAllowedCharacters: Self.safeKeyCharSet) ?? objectKey
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/r2/buckets/\(bucketName)/objects/\(encodedKey)",
            method: "PUT", contentType: Self.resolvedContentType(contentType))
        let (data, http) = try await client.performUpload(request, fromFile: fileURL)
        guard (200 ... 299).contains(http.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: http.statusCode, defaultMessage: String(localized: "Failed to upload file (HTTP \(http.statusCode))"))
        }
    }

    func deleteR2Object(accountId: String, bucketName: String, objectKey: String) async throws {
        let encodedKey = objectKey.addingPercentEncoding(withAllowedCharacters: Self.safeKeyCharSet) ?? objectKey
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/objects/\(encodedKey)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func getR2ManagedDomain(accountId: String, bucketName: String) async throws -> R2ManagedDomain {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/managed")
        let (dom, _): (R2ManagedDomain?, ResultInfo?) = try await client.performRequest(request)
        // Never fabricate a disabled managed domain: the toggle would act
        // on a state Cloudflare never reported.
        guard let dom else { throw APIError.invalidResponse }
        return dom
    }

    func setR2ManagedDomain(accountId: String, bucketName: String, enabled: Bool) async throws {
        let payload = ["enabled": enabled]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/managed", method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }

    func getR2CustomDomains(accountId: String, bucketName: String) async throws -> [R2CustomDomain] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/custom")
        struct R2CustomDomainsRes: Codable {
            let domains: [R2CustomDomain]?
        }
        // One request, decoded either way; a failure must not be retried
        // silently or reported as "no custom domains".
        let rawData = try await client.performDataRequest(request)
        struct Envelope: Codable {
            let success: Bool?
            let result: R2CustomDomainsRes?
        }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: rawData) {
            if envelope.success == false {
                throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read custom domains")
            }
            if let domains = envelope.result?.domains {
                return domains
            }
        }
        struct ArrayEnvelope: Codable {
            let success: Bool?
            let result: [R2CustomDomain]?
        }
        if let envelope = try? JSONDecoder().decode(ArrayEnvelope.self, from: rawData),
           let domains = envelope.result {
            return domains
        }
        throw APIError.fromCloudflareResponse(data: rawData, defaultMessage: "Unable to read custom domains")
    }

    func deleteR2CustomDomain(accountId: String, bucketName: String, domain: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/custom/\(domain)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func getR2CORS(accountId: String, bucketName: String) async throws -> [R2CORSRule] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/cors")
        struct CORSResponse: Codable {
            let rules: [R2CORSRule]?
        }
        do {
            let (res, _): (CORSResponse?, ResultInfo?) = try await client.performRequest(request)
            return res?.rules ?? []
        } catch where APIError.hasCloudflareCode(error, in: Self.corsNotConfiguredCodes) {
            // A bucket without CORS answers 404 "The CORS configuration does not exist." That is an empty list.
            return []
        }
    }

    /// 10059: no CORS configuration on the bucket (live account, 2026-12-25).
    static let corsNotConfiguredCodes: Set<Int> = [10059]

    func putR2CORS(accountId: String, bucketName: String, rules: [R2CORSRule]) async throws {
        let data = try JSONEncoder().encode(["rules": rules])
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/cors", method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }

    func deleteR2CORS(accountId: String, bucketName: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/cors", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    // MARK: - Custom domain attach / edit (Phase 3b)

    func attachR2CustomDomain(accountId: String, bucketName: String, draft: R2CustomDomainDraft) async throws {
        let data = try JSONSerialization.data(withJSONObject: draft.createBody)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/custom", method: "POST", body: data)
        try await client.performVoidRequest(request)
    }

    func updateR2CustomDomain(accountId: String, bucketName: String, domain: String, enabled: Bool?, minTLS: String?) async throws {
        var payload: [String: Any] = [:]
        if let enabled { payload["enabled"] = enabled }
        if let minTLS { payload["minTLS"] = minTLS }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/domains/custom/\(domain)", method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }

    // MARK: - Lifecycle rules (Phase 3b)

    func getR2Lifecycle(accountId: String, bucketName: String) async throws -> [R2LifecycleRuleDraft] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/lifecycle")
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        // Missing result is not "no rules": saving would PUT an empty list
        // over the real lifecycle configuration.
        guard let raw else { throw APIError.invalidResponse }
        return R2LifecyclePayload.parse(raw)
    }

    func putR2Lifecycle(accountId: String, bucketName: String, rules: [R2LifecycleRuleDraft]) async throws {
        let data = try JSONSerialization.data(withJSONObject: R2LifecyclePayload.body(rules: rules).foundationObject)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/r2/buckets/\(bucketName)/lifecycle", method: "PUT", body: data)
        try await client.performVoidRequest(request)
    }
}
