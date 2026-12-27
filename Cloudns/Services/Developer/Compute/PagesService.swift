import Foundation

protocol PagesServiceProtocol: Sendable {
    func getPagesProjects(accountId: String) async throws -> [PagesProject]
    func getPagesProject(accountId: String, projectName: String) async throws -> PagesProject
    func listPagesProjects(accountId: String) async throws -> [PagesProject]
    func createPagesProject(accountId: String, name: String, productionBranch: String) async throws -> PagesProject
    func deletePagesProject(accountId: String, projectName: String) async throws
    func updatePagesProject(
        accountId: String, projectName: String, buildCommand: String?, destinationDir: String?,
        rootDir: String?, productionBranch: String?, buildConfig: PagesBuildConfig?
    ) async throws
    func getPagesDeployments(accountId: String, projectName: String) async throws -> [PagesDeployment]
    func getPagesDomains(accountId: String, projectName: String) async throws -> [PagesDomain]
    func addPagesDomain(accountId: String, projectName: String, domain: String) async throws
    func deletePagesDomain(accountId: String, projectName: String, domain: String) async throws
    func rollbackPagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws
    func retryPagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws
    func deletePagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws
    func getPagesDeploymentLogs(accountId: String, projectName: String, deploymentId: String) async throws -> [PagesDeploymentLog]
    func updatePagesEnvVars(
        accountId: String, projectName: String, environment: String,
        envVars: [String: PagesEnvVarValue], deletedKeys: [String]
    ) async throws
    func connectPagesSource(accountId: String, projectName: String, draft: PagesSourceDraft) async throws
    func disconnectPagesSource(accountId: String, projectName: String) async throws
    func createPagesDeployment(accountId: String, projectName: String, branch: String?) async throws -> PagesDeployment
    func updatePagesResourceBindings(accountId: String, projectName: String, environment: String, kvNamespaces: [String: PagesKVBinding]?, d1Databases: [String: PagesD1Binding]?, r2Buckets: [String: PagesR2Binding]?, aiBindings: [String: PagesAIBinding]?) async throws
}

final class PagesService: PagesServiceProtocol {
    static let shared = PagesService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func getPagesProjects(accountId: String) async throws -> [PagesProject] {
        try await listPagesProjects(accountId: accountId)
    }

    /// Single project with full `deployment_configs`. List snapshots may omit them,
    /// and whole-set PATCHes built from a partial snapshot would delete the rest.
    func getPagesProject(accountId: String, projectName: String) async throws -> PagesProject {
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/pages/projects/\(projectName)"
        )
        let (project, _): (PagesProject?, ResultInfo?) = try await client.performRequest(request)
        guard let project else { throw APIError.cloudflareError("Failed to load pages project") }
        return project
    }

    func listPagesProjects(accountId: String) async throws -> [PagesProject] {
        // The API returns at most 10 projects per page; fetch every page.
        let projects: [PagesProject] = try await PaginatedFetch.allPages(path: "accounts/\(accountId)/pages/projects", perPage: 10)
        return projects
    }

    func createPagesProject(accountId: String, name: String, productionBranch: String = "main") async throws -> PagesProject {
        let payload: [String: Any] = ["name": name, "production_branch": productionBranch]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects", method: "POST", body: data)
        let (project, _): (PagesProject?, ResultInfo?) = try await client.performRequest(request)
        guard let p = project else { throw APIError.cloudflareError("Failed to create pages project") }
        return p
    }

    func deletePagesProject(accountId: String, projectName: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func updatePagesProject(
        accountId: String,
        projectName: String,
        buildCommand: String? = nil,
        destinationDir: String? = nil,
        rootDir: String? = nil,
        productionBranch: String? = nil,
        buildConfig: PagesBuildConfig? = nil
    ) async throws {
        var payload: [String: Any] = [:]
        if let b = buildConfig {
            var bDict: [String: Any] = [:]
            if let cmd = b.buildCommand { bDict["build_command"] = cmd }
            if let dest = b.destinationDir { bDict["destination_dir"] = dest }
            if let root = b.rootDir { bDict["root_dir"] = root }
            // Carry the web-analytics fields too: an object-level PATCH would
            // otherwise clear them when only the build fields are edited.
            if let tag = b.webAnalyticsTag { bDict["web_analytics_tag"] = tag }
            if let token = b.webAnalyticsToken { bDict["web_analytics_token"] = token }
            payload["build_config"] = bDict
        } else if buildCommand != nil || destinationDir != nil || rootDir != nil {
            var bDict: [String: Any] = [:]
            if let cmd = buildCommand { bDict["build_command"] = cmd }
            if let dest = destinationDir { bDict["destination_dir"] = dest }
            if let root = rootDir { bDict["root_dir"] = root }
            payload["build_config"] = bDict
        }
        if let branch = productionBranch {
            payload["production_branch"] = branch
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)", method: "PATCH", body: data)
        try await client.performVoidRequest(request)
    }

    func getPagesDeployments(accountId: String, projectName: String) async throws -> [PagesDeployment] {
        // Newest first; follow pagination for the most recent 100 deployments
        // (older history can be thousands of entries and is not needed on a phone).
        let deps: [PagesDeployment] = try await PaginatedFetch.allPages(
            path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments",
            perPage: 25,
            maxPages: 4,
            allowTruncation: true
        )
        return deps
    }

    func getPagesDomains(accountId: String, projectName: String) async throws -> [PagesDomain] {
        // Pages list caps are tighter than most endpoints: domains and
        // deployments allow at most 25 per page, projects at most 10.
        // Exceeding them fails the whole request with error 8000024.
        try await PaginatedFetch.allPages(
            path: "accounts/\(accountId)/pages/projects/\(projectName)/domains", perPage: 25)
    }

    func addPagesDomain(accountId: String, projectName: String, domain: String) async throws {
        let payload: [String: Any] = ["name": domain]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/domains", method: "POST", body: data)
        try await client.performVoidRequest(request)
    }

    func deletePagesDomain(accountId: String, projectName: String, domain: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/domains/\(domain)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func rollbackPagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments/\(deploymentId)/rollback", method: "POST")
        try await client.performVoidRequest(request)
    }

    func retryPagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments/\(deploymentId)/retry", method: "POST")
        try await client.performVoidRequest(request)
    }

    func deletePagesDeployment(accountId: String, projectName: String, deploymentId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments/\(deploymentId)", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    func getPagesDeploymentLogs(accountId: String, projectName: String, deploymentId: String) async throws -> [PagesDeploymentLog] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments/\(deploymentId)/history/logs")
        let (logs, _): (PagesDeploymentLogsResult?, ResultInfo?) = try await client.performRequest(request)
        return logs?.data ?? []
    }

    /// `env_vars` is a merge patch: omitting a key keeps it, setting it to
    /// `null` deletes it (documented on the update-project endpoint). Callers
    /// therefore send only the entries they changed plus `deletedKeys`;
    /// resending the whole set would also resend secrets without a value.
    func updatePagesEnvVars(
        accountId: String, projectName: String, environment: String,
        envVars: [String: PagesEnvVarValue], deletedKeys: [String] = []
    ) async throws {
        var envVarsDict: [String: Any] = [:]
        for (k, v) in envVars {
            var varDict: [String: Any] = ["type": v.type ?? (v.isSecret ? "secret_text" : "plain_text")]
            if let val = v.value { varDict["value"] = val }
            envVarsDict[k] = varDict
        }
        for key in deletedKeys where envVars[key] == nil {
            envVarsDict[key] = NSNull()
        }
        let payload: [String: Any] = [
            "deployment_configs": [
                environment: [
                    "env_vars": envVarsDict
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)", method: "PATCH", body: data)
        try await client.performVoidRequest(request)
    }

    /// Connects a GitHub/GitLab repository (`POST .../source`). Every config
    /// field is required by the API schema, so the defaults the dashboard
    /// would choose (watch all paths, no branch filters) are sent explicitly.
    /// Fails unless the Cloudflare Git app is already authorized for the
    /// owner; that authorization cannot be done through this API.
    func connectPagesSource(accountId: String, projectName: String, draft: PagesSourceDraft) async throws {
        let payload: [String: Any] = [
            "type": draft.type,
            "config": [
                "deployments_enabled": draft.productionDeploymentsEnabled
                    || draft.previewDeploymentSetting != "none",
                "owner": draft.owner.trimmingCharacters(in: .whitespaces),
                "owner_id": draft.ownerId.trimmingCharacters(in: .whitespaces),
                "path_excludes": [String](),
                "path_includes": ["*"],
                "pr_comments_enabled": draft.prCommentsEnabled,
                "preview_branch_excludes": [String](),
                "preview_branch_includes": [String](),
                "preview_deployment_setting": draft.previewDeploymentSetting,
                "production_branch": draft.productionBranch.trimmingCharacters(in: .whitespaces),
                "production_deployments_enabled": draft.productionDeploymentsEnabled,
                "repo_id": draft.repoId.trimmingCharacters(in: .whitespaces),
                "repo_name": draft.repoName.trimmingCharacters(in: .whitespaces)
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/pages/projects/\(projectName)/source", method: "POST", body: data)
        try await client.performVoidRequest(request)
    }

    func disconnectPagesSource(accountId: String, projectName: String) async throws {
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/pages/projects/\(projectName)/source", method: "DELETE")
        try await client.performVoidRequest(request)
    }

    /// Triggers a build of a Git-connected project (`POST .../deployments`
    /// with only the `branch` form field; omitted means the production
    /// branch). Direct Upload projects need a manifest of pre-uploaded
    /// assets instead, so callers must only offer this when a source exists.
    func createPagesDeployment(accountId: String, projectName: String, branch: String? = nil) async throws -> PagesDeployment {
        let boundary = "cloudns-\(UUID().uuidString)"
        var parts: [MultipartPart] = []
        if let branch, !branch.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(MultipartPart(
                name: "branch", filename: nil, contentType: nil,
                data: Data(branch.trimmingCharacters(in: .whitespaces).utf8)))
        }
        let request = try factory.createAuthenticatedRequest(
            path: "accounts/\(accountId)/pages/projects/\(projectName)/deployments",
            method: "POST",
            body: MultipartFormData.encode(parts: parts, boundary: boundary),
            contentType: "multipart/form-data; boundary=\(boundary)")
        let (deployment, _): (PagesDeployment?, ResultInfo?) = try await client.performRequest(request)
        guard let deployment else { throw APIError.cloudflareError("Failed to start deployment") }
        return deployment
    }

    func updatePagesResourceBindings(
        accountId: String,
        projectName: String,
        environment: String,
        kvNamespaces: [String: PagesKVBinding]? = nil,
        d1Databases: [String: PagesD1Binding]? = nil,
        r2Buckets: [String: PagesR2Binding]? = nil,
        aiBindings: [String: PagesAIBinding]? = nil
    ) async throws {
        var envConfigDict: [String: Any] = [:]
        if let kv = kvNamespaces {
            var kvDict: [String: Any] = [:]
            for (k, v) in kv {
                guard let nsId = v.namespaceId, !nsId.isEmpty else {
                    throw APIError.cloudflareError(String(localized: "Binding \(k) is missing its KV namespace ID."))
                }
                kvDict[k] = ["namespace_id": nsId]
            }
            envConfigDict["kv_namespaces"] = kvDict
        }
        if let d1 = d1Databases {
            var d1Dict: [String: Any] = [:]
            for (k, v) in d1 {
                guard let id = v.id, !id.isEmpty else {
                    throw APIError.cloudflareError(String(localized: "Binding \(k) is missing its D1 database ID."))
                }
                d1Dict[k] = ["id": id]
            }
            envConfigDict["d1_databases"] = d1Dict
        }
        if let r2 = r2Buckets {
            var r2Dict: [String: Any] = [:]
            for (k, v) in r2 {
                guard let name = v.name, !name.isEmpty else {
                    throw APIError.cloudflareError(String(localized: "Binding \(k) is missing its R2 bucket name."))
                }
                r2Dict[k] = ["name": name]
            }
            envConfigDict["r2_buckets"] = r2Dict
        }
        if let ai = aiBindings {
            var aiDict: [String: Any] = [:]
            for (k, v) in ai {
                aiDict[k] = ["project_id": v.projectId ?? ""]
            }
            envConfigDict["ai_bindings"] = aiDict
        }

        let payload: [String: Any] = [
            "deployment_configs": [
                environment: envConfigDict
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/pages/projects/\(projectName)", method: "PATCH", body: data)
        try await client.performVoidRequest(request)
    }
}
