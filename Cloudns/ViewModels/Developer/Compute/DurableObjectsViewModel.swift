import Combine
import Foundation
import SwiftUI

@MainActor
final class DurableObjectsViewModel: BaseLoadableViewModel {
    let accountId: String
    private let doService: DurableObjectServiceProtocol

    @Published var namespaces: [DurableObjectNamespace] = []

    init(accountId: String, doService: DurableObjectServiceProtocol = DurableObjectService.shared) {
        self.accountId = accountId
        self.doService = doService
        super.init()
    }

    func fetchNamespaces() async {
        await executeLoadingTask {
            self.namespaces = try await self.doService.listDONamespaces(accountId: self.accountId)
        }
    }
}
