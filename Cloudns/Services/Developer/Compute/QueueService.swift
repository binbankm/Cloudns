import Foundation

protocol QueueServiceProtocol: Sendable {
    func listQueues(accountId: String) async throws -> [CFQueue]
    func createQueue(accountId: String, name: String) async throws -> CFQueue
    func deleteQueue(accountId: String, queueId: String) async throws
    func purgeQueue(accountId: String, queueId: String) async throws
    /// `GET accounts/{account_id}/queues/{queue_id}/consumers`
    func listConsumers(accountId: String, queueId: String) async throws -> [CFQueueConsumer]
    /// `POST …/consumers` (create) or `PUT …/consumers/{consumer_id}` (replace).
    func saveConsumer(accountId: String, queueId: String, consumerId: String?, body: JSONValue) async throws
    func deleteConsumer(accountId: String, queueId: String, consumerId: String) async throws
    /// `POST …/messages` (push one message). Returns the backlog count when Cloudflare reports it.
    func pushMessage(accountId: String, queueId: String, body: JSONValue) async throws -> Int?
}

final class QueueService: QueueServiceProtocol {
    static let shared = QueueService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared
    private let jsonClient: CloudflareJSONClientProtocol = CloudflareJSONClient.shared

    private init() {}

    func getQueues(accountId: String) async throws -> [CFQueue] {
        try await listQueues(accountId: accountId)
    }

    func listQueues(accountId: String) async throws -> [CFQueue] {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/queues")
        let (queues, _): ([CFQueue]?, ResultInfo?) = try await client.performRequest(request)
        return queues ?? []
    }

    func createQueue(accountId: String, name: String) async throws -> CFQueue {
        let payload = ["queue_name": name]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/queues", method: "POST", body: data)
        let (queue, _): (CFQueue?, ResultInfo?) = try await client.performRequest(request)
        guard let q = queue else { throw APIError.cloudflareError("Failed to create queue") }
        return q
    }

    func deleteQueue(accountId: String, queueId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/queues/\(queueId)", method: "DELETE")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }

    func purgeQueue(accountId: String, queueId: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "accounts/\(accountId)/queues/\(queueId)/purge", method: "POST")
        struct Res: Codable { let id: String? }
        let (_, _): (Res?, ResultInfo?) = try await client.performRequest(request)
    }
}

extension QueueService {
    private func consumersPath(accountId: String, queueId: String) -> String {
        "accounts/\(accountId)/queues/\(queueId)/consumers"
    }

    func listConsumers(accountId: String, queueId: String) async throws -> [CFQueueConsumer] {
        let raw = try await jsonClient.list(consumersPath(accountId: accountId, queueId: queueId))
        return raw.compactMap { item in
            guard let data = try? JSONSerialization.data(withJSONObject: item.foundationObject) else { return nil }
            return try? JSONDecoder().decode(CFQueueConsumer.self, from: data)
        }
    }

    func saveConsumer(accountId: String, queueId: String, consumerId: String?, body: JSONValue) async throws {
        let base = consumersPath(accountId: accountId, queueId: queueId)
        if let consumerId {
            try await jsonClient.send("\(base)/\(consumerId)", method: "PUT", body: body)
        } else {
            try await jsonClient.send(base, method: "POST", body: body)
        }
    }

    func deleteConsumer(accountId: String, queueId: String, consumerId: String) async throws {
        let base = consumersPath(accountId: accountId, queueId: queueId)
        try await jsonClient.send("\(base)/\(consumerId)", method: "DELETE")
    }

    func pushMessage(accountId: String, queueId: String, body: JSONValue) async throws -> Int? {
        let raw = try await jsonClient.send(
            "accounts/\(accountId)/queues/\(queueId)/messages", method: "POST", body: body
        )
        return raw?["metadata"]?["metrics"]?["backlog_count"]?.intValue
    }
}
