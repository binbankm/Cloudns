import Foundation

// MARK: - Pages Models

public struct PagesProject: Codable, Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let subdomain: String?
    public let domains: [String]?
    public let productionBranch: String?
    public let createdOn: String?
    public let buildConfig: PagesBuildConfig?
    public let source: PagesProjectSource?
    public let deploymentConfigs: PagesDeploymentConfigs?
    /// Most recent deployment of the project (Cloudflare `latest_deployment`).
    public let latestDeployment: PagesDeployment?

    /// True when the most recent deployment stopped at a failed stage.
    /// The latest deployment's stage status (`success`, `failure`, `active`, `idle`, `canceled`,
    /// `skipped`), or `unknown` when Cloudflare returned no deployment. Shown by the Pages widget.
    public var latestDeploymentStageStatus: String {
        latestDeployment?.latestStage?.status?.lowercased() ?? "unknown"
    }

    public var latestDeploymentFailed: Bool {
        latestDeployment?.latestStage?.status?.lowercased() == "failure"
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, subdomain, domains
        case productionBranch = "production_branch"
        case createdOn = "created_on"
        case buildConfig = "build_config"
        case source
        case deploymentConfigs = "deployment_configs"
        case latestDeployment = "latest_deployment"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.subdomain = try container.decodeIfPresent(String.self, forKey: .subdomain)
        self.domains = try container.decodeIfPresent([String].self, forKey: .domains)
        self.productionBranch = try container.decodeIfPresent(String.self, forKey: .productionBranch)
        self.createdOn = try container.decodeIfPresent(String.self, forKey: .createdOn)
        self.buildConfig = try container.decodeIfPresent(PagesBuildConfig.self, forKey: .buildConfig)
        self.source = try container.decodeIfPresent(PagesProjectSource.self, forKey: .source)
        self.deploymentConfigs = try container.decodeIfPresent(PagesDeploymentConfigs.self, forKey: .deploymentConfigs)
        self.latestDeployment = try? container.decodeIfPresent(PagesDeployment.self, forKey: .latestDeployment)
    }

    public init(
        id: String,
        name: String,
        subdomain: String? = nil,
        domains: [String]? = nil,
        productionBranch: String? = nil,
        latestDeployment: PagesDeployment? = nil
    ) {
        self.id = id
        self.name = name
        self.subdomain = subdomain
        self.domains = domains
        self.productionBranch = productionBranch
        self.createdOn = nil
        self.buildConfig = nil
        self.source = nil
        self.deploymentConfigs = nil
        self.latestDeployment = latestDeployment
    }
}

public struct PagesProjectSource: Codable, Equatable, Sendable {
    public let type: String?
    public let config: PagesProjectSourceConfig?
}

public struct PagesProjectSourceConfig: Codable, Equatable, Sendable {
    public let repoName: String?
    public let repoId: String?
    public let owner: String?
    public let ownerId: String?
    public let productionBranch: String?
    /// Deprecated master switch; superseded by the two fields below.
    public let deploymentsEnabled: Bool?
    public let productionDeploymentsEnabled: Bool?
    /// `all`, `none`, or `custom`.
    public let previewDeploymentSetting: String?
    public let prCommentsEnabled: Bool?

    enum CodingKeys: String, CodingKey {
        case repoName = "repo_name"
        case repoId = "repo_id"
        case owner
        case ownerId = "owner_id"
        case productionBranch = "production_branch"
        case deploymentsEnabled = "deployments_enabled"
        case productionDeploymentsEnabled = "production_deployments_enabled"
        case previewDeploymentSetting = "preview_deployment_setting"
        case prCommentsEnabled = "pr_comments_enabled"
    }
}

/// Everything `POST .../pages/projects/{name}/source` requires. The connect
/// endpoint takes the provider's numeric owner/repository IDs, not just
/// names, and only works once the Cloudflare Workers & Pages app has been
/// authorized for that GitHub/GitLab account (dashboard/provider side);
/// the API cannot perform that OAuth authorization itself.
public struct PagesSourceDraft: Equatable, Sendable {
    /// `github` or `gitlab`.
    public var type: String
    public var owner: String
    public var ownerId: String
    public var repoName: String
    public var repoId: String
    public var productionBranch: String
    public var productionDeploymentsEnabled: Bool
    /// `all`, `none`, or `custom`.
    public var previewDeploymentSetting: String
    public var prCommentsEnabled: Bool

    public init(
        type: String = "github",
        owner: String = "",
        ownerId: String = "",
        repoName: String = "",
        repoId: String = "",
        productionBranch: String = "main",
        productionDeploymentsEnabled: Bool = true,
        previewDeploymentSetting: String = "all",
        prCommentsEnabled: Bool = true
    ) {
        self.type = type
        self.owner = owner
        self.ownerId = ownerId
        self.repoName = repoName
        self.repoId = repoId
        self.productionBranch = productionBranch
        self.productionDeploymentsEnabled = productionDeploymentsEnabled
        self.previewDeploymentSetting = previewDeploymentSetting
        self.prCommentsEnabled = prCommentsEnabled
    }

    public var isComplete: Bool {
        [owner, ownerId, repoName, repoId, productionBranch]
            .allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

public struct PagesDeploymentConfigs: Codable, Equatable, Sendable {
    public let production: PagesEnvConfig?
    public let preview: PagesEnvConfig?
}

public struct PagesEnvConfig: Codable, Equatable, Sendable {
    public let envVars: [String: PagesEnvVarValue]?
    public let compatibilityDate: String?
    public let compatibilityFlags: [String]?
    public let d1Databases: [String: PagesD1Binding]?
    public let kvNamespaces: [String: PagesKVBinding]?
    public let r2Buckets: [String: PagesR2Binding]?
    public let aiBindings: [String: PagesAIBinding]?
    public let queueProducers: [String: PagesQueueBinding]?

    enum CodingKeys: String, CodingKey {
        case envVars = "env_vars"
        case compatibilityDate = "compatibility_date"
        case compatibilityFlags = "compatibility_flags"
        case d1Databases = "d1_databases"
        case kvNamespaces = "kv_namespaces"
        case r2Buckets = "r2_buckets"
        case aiBindings = "ai_bindings"
        case queueProducers = "queue_producers"
    }
}

public struct PagesEnvVarValue: Codable, Equatable, Sendable {
    public let value: String?
    public let type: String?

    public var isSecret: Bool { type == "secret_text" }

    public init(value: String?, type: String? = "plain_text") {
        self.value = value
        self.type = type
    }
}

public struct PagesD1Binding: Codable, Equatable, Sendable {
    public let id: String?
    public init(id: String?) { self.id = id }
}

public struct PagesKVBinding: Codable, Equatable, Sendable {
    public let namespaceId: String?
    enum CodingKeys: String, CodingKey {
        case namespaceId = "namespace_id"
    }

    public init(namespaceId: String?) { self.namespaceId = namespaceId }
}

public struct PagesR2Binding: Codable, Equatable, Sendable {
    public let name: String?
    public init(name: String?) { self.name = name }
}

public struct PagesAIBinding: Codable, Equatable, Sendable {
    public let projectId: String?
    enum CodingKeys: String, CodingKey {
        case projectId = "project_id"
    }

    public init(projectId: String? = "") { self.projectId = projectId }
}

public struct PagesQueueBinding: Codable, Equatable, Sendable {
    public let name: String?
    public init(name: String?) { self.name = name }
}

public struct PagesBuildConfig: Codable, Equatable, Sendable {
    public let buildCommand: String?
    public let destinationDir: String?
    public let rootDir: String?
    public let webAnalyticsTag: String?
    public let webAnalyticsToken: String?

    enum CodingKeys: String, CodingKey {
        case buildCommand = "build_command"
        case destinationDir = "destination_dir"
        case rootDir = "root_dir"
        case webAnalyticsTag = "web_analytics_tag"
        case webAnalyticsToken = "web_analytics_token"
    }
}

public struct PagesDomain: Codable, Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let status: String?
    public let sslStatus: String?
    public let verificationStatus: String?
    public let createdOn: String?

    enum CodingKeys: String, CodingKey {
        case name, status
        case sslStatus = "ssl_status"
        case verificationStatus = "verification_status"
        case createdOn = "created_on"
    }

    public init(
        name: String,
        status: String? = nil,
        sslStatus: String? = nil,
        verificationStatus: String? = nil,
        createdOn: String? = nil
    ) {
        self.name = name
        self.status = status
        self.sslStatus = sslStatus
        self.verificationStatus = verificationStatus
        self.createdOn = createdOn
    }
}

public struct PagesDeployment: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let url: String?
    public let environment: String?
    public let createdOn: String?
    public let modifiedOn: String?
    public let latestStage: PagesStage?
    public let deploymentTrigger: PagesTrigger?

    enum CodingKeys: String, CodingKey {
        case id, url, environment
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case latestStage = "latest_stage"
        case deploymentTrigger = "deployment_trigger"
    }

    public init(
        id: String,
        url: String? = nil,
        environment: String? = nil,
        createdOn: String? = nil,
        modifiedOn: String? = nil,
        latestStage: PagesStage? = nil,
        deploymentTrigger: PagesTrigger? = nil
    ) {
        self.id = id
        self.url = url
        self.environment = environment
        self.createdOn = createdOn
        self.modifiedOn = modifiedOn
        self.latestStage = latestStage
        self.deploymentTrigger = deploymentTrigger
    }
}

public struct PagesDeploymentLog: Codable, Identifiable, Equatable, Sendable {
    public var id: String { "\(ts)-\(line.hashValue)" }
    public let ts: String
    public let line: String
}

public struct PagesDeploymentLogsResult: Codable, Sendable {
    public let total: Int?
    public let data: [PagesDeploymentLog]?
}

public struct PagesStage: Codable, Equatable, Sendable {
    public let name: String?
    public let status: String?
    public let startedOn: String?
    public let endedOn: String?

    public init(name: String? = nil, status: String? = nil, startedOn: String? = nil, endedOn: String? = nil) {
        self.name = name
        self.status = status
        self.startedOn = startedOn
        self.endedOn = endedOn
    }

    enum CodingKeys: String, CodingKey {
        case name, status
        case startedOn = "started_on"
        case endedOn = "ended_on"
    }
}

public struct PagesTrigger: Codable, Equatable, Sendable {
    public let type: String?
    public let metadata: PagesTriggerMetadata?
}

public struct PagesTriggerMetadata: Codable, Equatable, Sendable {
    public let branch: String?
    public let commitHash: String?
    public let commitMessage: String?

    enum CodingKeys: String, CodingKey {
        case branch
        case commitHash = "commit_hash"
        case commitMessage = "commit_message"
    }
}
