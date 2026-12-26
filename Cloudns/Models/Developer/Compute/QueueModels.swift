import Foundation

// MARK: - Cloudflare Queues Models

public struct CFQueue: Codable, Identifiable, Equatable, Sendable {
    public var id: String { queueId ?? queueName }
    public let queueId: String?
    public let queueName: String
    public let createdOn: String?
    public let modifiedOn: String?
    public let settings: CFQueueSettings?
    public let producers: [CFQueueProducer]?
    public let consumers: [CFQueueConsumer]?

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id"
        case queueName = "queue_name"
        case createdOn = "created_on"
        case modifiedOn = "modified_on"
        case settings, producers, consumers
    }

    public init(queueId: String?, queueName: String, createdOn: String? = nil, modifiedOn: String? = nil, settings: CFQueueSettings? = nil, producers: [CFQueueProducer]? = nil, consumers: [CFQueueConsumer]? = nil) {
        self.queueId = queueId
        self.queueName = queueName
        self.createdOn = createdOn
        self.modifiedOn = modifiedOn
        self.settings = settings
        self.producers = producers
        self.consumers = consumers
    }
}

public struct CFQueueSettings: Codable, Equatable, Sendable {
    public let deliveryDelay: Int?
    public let messageRetentionPeriod: Int?
    public let deliveryPaused: Bool?

    enum CodingKeys: String, CodingKey {
        case deliveryDelay = "delivery_delay"
        case messageRetentionPeriod = "message_retention_period"
        case deliveryPaused = "delivery_paused"
    }
}

public struct CFQueueProducer: Codable, Equatable, Identifiable, Sendable {
    public var id: String { script ?? "\(service ?? "")-\(environment ?? "")" }
    public let service: String?
    public let environment: String?
    public let script: String?
}

public struct CFQueueConsumer: Codable, Equatable, Identifiable, Sendable {
    public var id: String { consumerId ?? scriptName ?? type ?? "consumer" }
    public let consumerId: String?
    /// `worker`, `http_pull`, or a type this build does not edit (shown read-only).
    public let type: String?
    public let scriptName: String?
    public let queueName: String?
    public let createdOn: String?
    /// Empty in API responses when unset; decoded as `nil`.
    public let deadLetterQueue: String?
    public let settings: CFQueueConsumerSettings?
    /// Legacy fields older responses carried; kept so nothing breaks if they reappear.
    public let service: String?
    public let environment: String?

    enum CodingKeys: String, CodingKey {
        case consumerId = "consumer_id"
        case type
        case scriptName = "script_name"
        case queueName = "queue_name"
        case createdOn = "created_on"
        case deadLetterQueue = "dead_letter_queue"
        case settings, service, environment
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        consumerId = try container.decodeIfPresent(String.self, forKey: .consumerId)
        type = try container.decodeIfPresent(String.self, forKey: .type)
        scriptName = try container.decodeIfPresent(String.self, forKey: .scriptName)
        queueName = try container.decodeIfPresent(String.self, forKey: .queueName)
        createdOn = try container.decodeIfPresent(String.self, forKey: .createdOn)
        let deadLetter = try container.decodeIfPresent(String.self, forKey: .deadLetterQueue)
        deadLetterQueue = (deadLetter?.isEmpty ?? true) ? nil : deadLetter
        settings = try container.decodeIfPresent(CFQueueConsumerSettings.self, forKey: .settings)
        service = try container.decodeIfPresent(String.self, forKey: .service)
        environment = try container.decodeIfPresent(String.self, forKey: .environment)
    }

    public init(
        consumerId: String? = nil, type: String? = nil, scriptName: String? = nil,
        queueName: String? = nil, createdOn: String? = nil, deadLetterQueue: String? = nil,
        settings: CFQueueConsumerSettings? = nil, service: String? = nil, environment: String? = nil
    ) {
        self.consumerId = consumerId
        self.type = type
        self.scriptName = scriptName
        self.queueName = queueName
        self.createdOn = createdOn
        self.deadLetterQueue = (deadLetterQueue?.isEmpty ?? true) ? nil : deadLetterQueue
        self.settings = settings
        self.service = service
        self.environment = environment
    }

    public var isEditableType: Bool { type == "worker" || type == "http_pull" }
}

public struct CFQueueConsumerSettings: Codable, Equatable, Sendable {
    public let batchSize: Int?
    public let maxBatchTimeout: Int?
    public let maxRetries: Int?
    public let maxWaitTimeMs: Int?
    public let retryDelay: Int?
    public let maxConcurrency: Int?
    public let visibilityTimeoutMs: Int?

    enum CodingKeys: String, CodingKey {
        case batchSize = "batch_size"
        case maxBatchTimeout = "max_batch_timeout"
        case maxRetries = "max_retries"
        case maxWaitTimeMs = "max_wait_time_ms"
        case retryDelay = "retry_delay"
        case maxConcurrency = "max_concurrency"
        case visibilityTimeoutMs = "visibility_timeout_ms"
    }

    public init(
        batchSize: Int? = nil, maxBatchTimeout: Int? = nil, maxRetries: Int? = nil,
        maxWaitTimeMs: Int? = nil, retryDelay: Int? = nil, maxConcurrency: Int? = nil,
        visibilityTimeoutMs: Int? = nil
    ) {
        self.batchSize = batchSize
        self.maxBatchTimeout = maxBatchTimeout
        self.maxRetries = maxRetries
        self.maxWaitTimeMs = maxWaitTimeMs
        self.retryDelay = retryDelay
        self.maxConcurrency = maxConcurrency
        self.visibilityTimeoutMs = visibilityTimeoutMs
    }
}
