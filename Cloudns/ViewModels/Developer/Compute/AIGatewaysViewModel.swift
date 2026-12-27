import Combine
import Foundation
import SwiftUI

@MainActor
final class AIGatewaysViewModel: BaseLoadableViewModel {
    let accountId: String
    private let aiService: AIServiceProtocol

    @Published var gateways: [AIGateway] = []

    init(accountId: String, aiService: AIServiceProtocol = AIService.shared) {
        self.accountId = accountId
        self.aiService = aiService
        super.init()
    }

    func fetchGateways() async {
        await executeLoadingTask {
            self.gateways = try await self.aiService.listAIGateways(accountId: self.accountId)
        }
    }

    func createGateway(id: String) async throws {
        try await aiService.createAIGateway(accountId: accountId, id: id)
        await fetchGateways()
    }

    func deleteGateway(id: String) async throws {
        try await aiService.deleteAIGateway(accountId: accountId, id: id)
        await fetchGateways()
    }
}
