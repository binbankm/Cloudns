import Foundation

protocol WorkerServiceProtocol: Sendable {
    func getWorkers(accountId: String) async throws -> [WorkerScript]
    func listWorkers(accountId: String) async throws -> [WorkerScript]
    func deleteWorker(accountId: String, scriptName: String) async throws
    func getWorkerContent(accountId: String, scriptName: String) async throws -> WorkerScriptContentResult
    func getWorkerScriptContent(accountId: String, scriptName: String) async throws -> String
    func uploadWorkerScript(accountId: String, scriptName: String, code: String, isModule: Bool) async throws
    func updateWorkerScriptContent(accountId: String, scriptName: String, content: WorkerScriptContentResult, editedModules: [String: String]) async throws
    func getWorkerBindings(accountId: String, scriptName: String) async throws -> [WorkerBinding]
    func patchWorkerBindings(accountId: String, scriptName: String, bindings: [WorkerBinding]) async throws
    func getWorkerSubdomain(accountId: String, scriptName: String) async throws -> WorkerSubdomain?
    func getWorkersAccountSubdomain(accountId: String) async throws -> String?
    func setWorkerSubdomain(accountId: String, scriptName: String, enabled: Bool) async throws
    func getWorkerSchedules(accountId: String, scriptName: String) async throws -> [WorkerSchedule]
    func putWorkerSchedules(accountId: String, scriptName: String, crons: [String]) async throws
    func getWorkerSecrets(accountId: String, scriptName: String) async throws -> [WorkerSecret]
    func putWorkerSecret(accountId: String, scriptName: String, name: String, text: String) async throws
    func deleteWorkerSecret(accountId: String, scriptName: String, name: String) async throws
    func getWorkerCustomDomains(accountId: String, scriptName: String) async throws -> [WorkerCustomDomain]
    func attachWorkerDomain(accountId: String, scriptName: String, hostname: String, zoneId: String) async throws
    func detachWorkerDomain(accountId: String, domainId: String) async throws
    func createWorkerTailSession(accountId: String, scriptName: String) async throws -> WorkerTailSession
    func deleteWorkerTailSession(accountId: String, scriptName: String, tailId: String) async throws
    func testWorkerDispatch(urlString: String, httpMethod: String, headers: [String: String], body: String?) async throws -> HTTPInspectionResult
    func getWorkerDeployments(accountId: String, scriptName: String) async throws -> [WorkerDeployment]
    func rollbackWorkerDeployment(accountId: String, scriptName: String, versionId: String) async throws
}

/// Concrete domain service for Cloudflare Workers scripts, triggers, and secrets
final class WorkerService: WorkerServiceProtocol {
    static let shared = WorkerService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getWorkers(accountId: String) async throws -> [WorkerScript] {
        try await listWorkers(accountId: accountId)
    }

    func listWorkers(accountId: String) async throws -> [WorkerScript] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts")
        let (scripts, _): ([WorkerScript]?, ResultInfo?) = try await client.performRequest(request)
        return scripts ?? []
    }

    func deleteWorkerScript(accountId: String, scriptName: String) async throws {
        try await deleteWorker(accountId: accountId, scriptName: scriptName)
    }

    func deleteWorker(accountId: String, scriptName: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)", method: "DELETE")
        struct DeleteRes: Codable { let id: String? }
        let (_, _): (DeleteRes?, ResultInfo?) = try await client.performRequest(request)
    }

    /// Compatibility date used for brand-new Workers created from the app.
    static let defaultCompatibilityDate = "2024-09-23"

    func getWorkerContent(accountId: String, scriptName: String) async throws -> WorkerScriptContentResult {
        // Official endpoint: returns multipart/form-data (ES modules, entrypoint in `cf-entrypoint`)
        // or application/javascript (service-worker syntax).
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/content/v2", contentType: "")
        let (data, response) = try await client.performRawRequest(request)
        if response.statusCode == 401 { throw APIError.unauthorized }
        guard (200 ... 299).contains(response.statusCode) else {
            throw APIError.fromCloudflareResponse(data: data, statusCode: response.statusCode, defaultMessage: "HTTP \(response.statusCode)")
        }

        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        if contentType.lowercased().contains("multipart/form-data"),
           let boundary = MultipartFormData.boundary(fromContentType: contentType) {
            let parts = MultipartFormData.parse(data: data, boundary: boundary)
            let entrypoint = response.value(forHTTPHeaderField: "cf-entrypoint")
            var hasBinary = false
            var modules: [WorkerModuleItem] = []
            for part in parts {
                let moduleName = part.filename ?? part.name
                guard !moduleName.isEmpty else { continue }
                guard let text = String(data: part.data, encoding: .utf8) else {
                    hasBinary = true
                    modules.append(WorkerModuleItem(name: moduleName, code: "", isMain: moduleName == entrypoint, contentType: part.contentType))
                    continue
                }
                let lowerType = (part.contentType ?? "").lowercased()
                if lowerType.contains("wasm") || lowerType.contains("octet-stream") {
                    hasBinary = true
                }
                modules.append(WorkerModuleItem(name: moduleName, code: text, isMain: moduleName == entrypoint, contentType: part.contentType))
            }
            let mainName = entrypoint ?? modules.first?.name
            modules = modules.map {
                WorkerModuleItem(name: $0.name, code: $0.code, isMain: $0.name == mainName, contentType: $0.contentType)
            }
            let mainCode = modules.first(where: { $0.name == mainName })?.code ?? modules.first?.code ?? ""
            return WorkerScriptContentResult(
                rawCode: mainCode,
                modules: modules,
                mainModuleName: mainName,
                isServiceWorker: false,
                hasBinaryModules: hasBinary
            )
        }

        // Service-worker syntax: a single script body
        let text = String(data: data, encoding: .utf8) ?? ""
        let bodyPartName = "worker.js"
        return WorkerScriptContentResult(
            rawCode: text,
            modules: [WorkerModuleItem(name: bodyPartName, code: text, isMain: true, contentType: "application/javascript")],
            mainModuleName: bodyPartName,
            isServiceWorker: true,
            hasBinaryModules: false
        )
    }

    func getWorkerScriptContent(accountId: String, scriptName: String) async throws -> String {
        try await getWorkerContent(accountId: accountId, scriptName: scriptName).rawCode
    }

    /// Replaces only the code of an existing Worker (`PUT .../content`).
    /// Bindings, compatibility date/flags and other settings are kept by Cloudflare.
    /// All modules are re-uploaded under their original names; modules present in `editedModules`
    /// (module name → new code) are replaced, the rest are sent back unchanged.
    func updateWorkerScriptContent(accountId: String, scriptName: String, content: WorkerScriptContentResult, editedModules: [String: String]) async throws {
        guard !content.hasBinaryModules else {
            throw APIError.cloudflareError(String(localized: "This Worker contains binary modules (e.g. WebAssembly) and cannot be saved from the app. Please deploy it with Wrangler."))
        }
        guard let mainName = content.mainModuleName, !content.modules.isEmpty else {
            throw APIError.cloudflareError(String(localized: "Unable to determine the Worker's main module."))
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var parts: [MultipartPart] = []
        let metadata: [String: Any] = content.isServiceWorker ? ["body_part": mainName] : ["main_module": mainName]
        parts.append(MultipartPart(
            name: "metadata",
            filename: nil,
            contentType: "application/json",
            data: try JSONSerialization.data(withJSONObject: metadata)
        ))
        for module in content.modules {
            let code = editedModules[module.name] ?? module.code
            let defaultType = content.isServiceWorker ? "application/javascript" : Self.defaultContentType(forModuleName: module.name)
            parts.append(MultipartPart(
                name: module.name,
                filename: module.name,
                contentType: module.contentType ?? defaultType,
                data: Data(code.utf8)
            ))
        }

        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/workers/scripts/\(scriptName)/content",
            method: "PUT",
            body: MultipartFormData.encode(parts: parts, boundary: boundary),
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        struct UploadRes: Codable { let id: String? }
        let (_, _): (UploadRes?, ResultInfo?) = try await client.performRequest(request)
    }

    /// Uploads a complete Worker script (used when creating a new Worker).
    func uploadWorkerScript(accountId: String, scriptName: String, code: String, isModule: Bool = false) async throws {
        let boundary = "Boundary-\(UUID().uuidString)"
        let partName = "worker.js"
        var metadata: [String: Any] = ["compatibility_date": Self.defaultCompatibilityDate]
        if isModule {
            metadata["main_module"] = partName
        } else {
            metadata["body_part"] = partName
        }
        let parts = [
            MultipartPart(name: "metadata", filename: nil, contentType: "application/json", data: try JSONSerialization.data(withJSONObject: metadata)),
            MultipartPart(name: partName, filename: partName, contentType: isModule ? "application/javascript+module" : "application/javascript", data: Data(code.utf8))
        ]
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/workers/scripts/\(scriptName)",
            method: "PUT",
            body: MultipartFormData.encode(parts: parts, boundary: boundary),
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        struct UploadRes: Codable { let id: String? }
        let (_, _): (UploadRes?, ResultInfo?) = try await client.performRequest(request)
    }

    private static func defaultContentType(forModuleName name: String) -> String {
        let lower = name.lowercased()
        if lower.hasSuffix(".map") { return "application/source-map" }
        if lower.hasSuffix(".py") { return "text/x-python" }
        if lower.hasSuffix(".txt") || lower.hasSuffix(".html") || lower.hasSuffix(".json") { return "text/plain" }
        if lower.hasSuffix(".cjs") { return "application/javascript" }
        return "application/javascript+module"
    }

    // MARK: - Settings / Bindings (official `/settings` endpoint)

    private struct WorkerScriptSettings: Codable, Sendable {
        let bindings: [WorkerBinding]?
    }

    func getWorkerBindings(accountId: String, scriptName: String) async throws -> [WorkerBinding] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/settings")
        let (settings, _): (WorkerScriptSettings?, ResultInfo?) = try await client.performRequest(request)
        return settings?.bindings ?? []
    }

    func patchWorkerBindings(accountId: String, scriptName: String, bindings: [WorkerBinding]) async throws {
        // PATCH .../settings with multipart `settings` part: {"bindings":[...]}
        // PATCH replaces the whole binding list. Binding kinds that `WorkerBinding` cannot fully
        // represent (Durable Objects, AI, Hyperdrive, …) and secrets without a value are sent as
        // `inherit`, so Cloudflare keeps them exactly as they were.
        let settingsData = try JSONSerialization.data(withJSONObject: ["bindings": bindings.map(Self.settingsPayload(for:))])
        let boundary = "Boundary-\(UUID().uuidString)"
        let body = MultipartFormData.encode(
            parts: [MultipartPart(name: "settings", filename: nil, contentType: "application/json", data: settingsData)],
            boundary: boundary
        )
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/workers/scripts/\(scriptName)/settings",
            method: "PATCH",
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        let (_, _): (WorkerScriptSettings?, ResultInfo?) = try await client.performRequest(request)
    }

    private static func settingsPayload(for binding: WorkerBinding) -> [String: Any] {
        var dict: [String: Any] = ["name": binding.name, "type": binding.type]
        switch binding.type {
        case "plain_text", "secret_text":
            guard let text = binding.text else { return ["name": binding.name, "type": "inherit"] }
            dict["text"] = text
        case "kv_namespace":
            guard let ns = binding.namespaceId else { return ["name": binding.name, "type": "inherit"] }
            dict["namespace_id"] = ns
        case "r2_bucket":
            guard let bucket = binding.bucketName else { return ["name": binding.name, "type": "inherit"] }
            dict["bucket_name"] = bucket
        case "d1":
            guard let db = binding.databaseId else { return ["name": binding.name, "type": "inherit"] }
            dict["id"] = db
        case "queue":
            guard let queue = binding.queueName else { return ["name": binding.name, "type": "inherit"] }
            dict["queue_name"] = queue
        case "service":
            guard let service = binding.service else { return ["name": binding.name, "type": "inherit"] }
            dict["service"] = service
            if let env = binding.environment { dict["environment"] = env }
        default:
            return ["name": binding.name, "type": "inherit"]
        }
        return dict
    }

    func getWorkerSubdomain(accountId: String, scriptName: String) async throws -> WorkerSubdomain? {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/subdomain")
        let (sub, _): (WorkerSubdomain?, ResultInfo?) = try await client.performRequest(request)
        return sub
    }

    /// The account's workers.dev subdomain (`<subdomain>.workers.dev`), or nil when the
    /// account has not chosen one yet. The script subdomain endpoint only returns
    /// `enabled`/`previews_enabled`, never the hostname.
    func getWorkersAccountSubdomain(accountId: String) async throws -> String? {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/subdomain")
        struct Res: Codable { let subdomain: String? }
        let (res, _): (Res?, ResultInfo?) = try await client.performRequest(request)
        guard let subdomain = res?.subdomain, !subdomain.isEmpty else { return nil }
        return subdomain
    }

    func setWorkerSubdomain(accountId: String, scriptName: String, enabled: Bool) async throws {
        let payload: [String: Any] = ["enabled": enabled]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/subdomain", method: "POST", body: data)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func getWorkerSchedules(accountId: String, scriptName: String) async throws -> [WorkerSchedule] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/schedules")
        let (res, _): (WorkerSchedulesResult?, ResultInfo?) = try await client.performRequest(request)
        return res?.schedules ?? []
    }

    func putWorkerSchedules(accountId: String, scriptName: String, crons: [String]) async throws {
        let schedules = crons.map { WorkerScheduleInput(cron: $0) }
        let data = try JSONEncoder().encode(schedules)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/schedules", method: "PUT", body: data)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func getWorkerSecrets(accountId: String, scriptName: String) async throws -> [WorkerSecret] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/secrets")
        let (sec, _): ([WorkerSecret]?, ResultInfo?) = try await client.performRequest(request)
        return sec ?? []
    }

    func putWorkerSecret(accountId: String, scriptName: String, name: String, text: String) async throws {
        let payload: [String: Any] = ["name": name, "text": text, "type": "secret_text"]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/secrets", method: "PUT", body: data)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func deleteWorkerSecret(accountId: String, scriptName: String, name: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/secrets/\(name)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func getWorkerCustomDomains(accountId: String, scriptName: String) async throws -> [WorkerCustomDomain] {
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/workers/domains",
            queryItems: [URLQueryItem(name: "service", value: scriptName)]
        )
        let (doms, _): ([WorkerCustomDomain]?, ResultInfo?) = try await client.performRequest(request)
        return (doms ?? []).filter { $0.service == scriptName }
    }

    func attachWorkerDomain(accountId: String, scriptName: String, hostname: String, zoneId: String) async throws {
        let payload: [String: Any] = ["hostname": hostname, "zone_id": zoneId, "service": scriptName, "environment": "production"]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/domains", method: "PUT", body: data)
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func detachWorkerDomain(accountId: String, domainId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/domains/\(domainId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func createWorkerTailSession(accountId: String, scriptName: String) async throws -> WorkerTailSession {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/tails", method: "POST")
        let (session, _): (WorkerTailSession?, ResultInfo?) = try await client.performRequest(request)
        guard let s = session else { throw APIError.cloudflareError("Failed to create tail session.") }
        return s
    }

    func deleteWorkerTailSession(accountId: String, scriptName: String, tailId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/workers/scripts/\(scriptName)/tails/\(tailId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}

extension WorkerService {
    func testWorkerDispatch(urlString: String, httpMethod: String, headers: [String: String], body: String?) async throws -> HTTPInspectionResult {
        guard let url = URL(string: urlString) else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = httpMethod
        request.timeoutInterval = 15.0
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        if let b = body, !b.isEmpty { request.httpBody = b.data(using: .utf8) }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15.0
        config.timeoutIntervalForResource = 30.0
        let session = URLSession(configuration: config)

        let startTime = CFAbsoluteTimeGetCurrent()
        let (asyncBytes, response) = try await session.bytes(for: request)
        let duration = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }

        var headerItems: [HTTPHeaderItem] = []
        for (k, v) in httpResponse.allHeaderFields { headerItems.append(HTTPHeaderItem(key: "\(k)", value: "\(v)")) }

        // Memory safety guard: cap maximum read to 1MB to prevent out-of-memory on large files
        let maxBytes = 1024 * 1024
        var collectedData = Data()
        var isTruncated = false

        for try await byte in asyncBytes {
            if collectedData.count >= maxBytes {
                isTruncated = true
                break
            }
            collectedData.append(byte)
        }

        var bodyString = String(bytes: collectedData, encoding: .utf8) ?? ""
        if isTruncated {
            bodyString += "\n\n⚠️ [Response truncated: payload exceeded 1MB memory safety limit]"
        }

        return HTTPInspectionResult(
            url: urlString,
            statusCode: httpResponse.statusCode,
            statusText: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode),
            headers: headerItems,
            cfRay: httpResponse.value(forHTTPHeaderField: "cf-ray"),
            cfCacheStatus: httpResponse.value(forHTTPHeaderField: "cf-cache-status"),
            server: httpResponse.value(forHTTPHeaderField: "server"),
            durationMs: duration,
            responseBody: bodyString
        )
    }

    func getWorkerDeployments(accountId: String, scriptName: String) async throws -> [WorkerDeployment] {
        // Fetch every page (the API returns 10 deployments per page by default).
        var all: [WorkerDeployment] = []
        var page = 1
        let maxPages = 50
        while page <= maxPages {
            let request = try factory.createAuthenticatedRequest(
                path: "accounts/\(accountId)/workers/scripts/\(scriptName)/deployments",
                queryItems: [URLQueryItem(name: "page", value: "\(page)"), URLQueryItem(name: "per_page", value: "100")]
            )
            let rawData = try await client.performDataRequest(request)
            let (list, info) = Self.decodeDeployments(rawData)
            all.append(contentsOf: list)
            guard let info, info.totalPages > page, !list.isEmpty else { break }
            page += 1
        }
        return all
    }

    private static func decodeDeployments(_ rawData: Data) -> ([WorkerDeployment], ResultInfo?) {
        // 1. { "result": { "deployments": [...] }, "result_info": {...} }
        struct ResWithDeployments: Codable {
            let result: WorkerDeploymentsResult?
            let result_info: ResultInfo?
        }
        if let decoded = try? JSONDecoder().decode(ResWithDeployments.self, from: rawData), let list = decoded.result?.deployments {
            return (list, decoded.result_info)
        }

        // 2. { "result": [WorkerDeployment], "result_info": {...} }
        struct ResWithArray: Codable {
            let result: [WorkerDeployment]?
            let result_info: ResultInfo?
        }
        if let decoded = try? JSONDecoder().decode(ResWithArray.self, from: rawData), let list = decoded.result {
            return (list, decoded.result_info)
        }

        // 3. { "deployments": [WorkerDeployment] }
        if let direct = try? JSONDecoder().decode(WorkerDeploymentsResult.self, from: rawData), let list = direct.deployments {
            return (list, nil)
        }

        // 4. [WorkerDeployment]
        if let directList = try? JSONDecoder().decode([WorkerDeployment].self, from: rawData) {
            return (directList, nil)
        }

        return ([], nil)
    }

    /// Rolls back by creating a new deployment that routes 100% of traffic to `versionId`
    /// (official `POST .../deployments`; there is no `/rollback` endpoint).
    func rollbackWorkerDeployment(accountId: String, scriptName: String, versionId: String) async throws {
        let payload: [String: Any] = [
            "strategy": "percentage",
            "versions": [["version_id": versionId, "percentage": 100]],
            "annotations": ["workers/message": "Rollback via Cloudns"]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/workers/scripts/\(scriptName)/deployments",
            method: "POST",
            body: data
        )
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}
