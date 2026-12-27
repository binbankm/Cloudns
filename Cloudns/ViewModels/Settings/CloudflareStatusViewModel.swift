import Combine
import Foundation
import SwiftUI

@MainActor
final class CloudflareStatusViewModel: BaseLoadableViewModel {
    @Published var summary: CFStatusSummary?

    private let statusService: CloudflareStatusServiceProtocol
    private var loadGeneration = 0

    init(statusService: CloudflareStatusServiceProtocol = CloudflareStatusService.shared) {
        self.statusService = statusService
        super.init()
    }

    func fetchStatus() async {
        loadGeneration += 1
        let generation = loadGeneration
        await executeLoadingTask {
            let res = try await self.statusService.fetchCloudflareStatus()
            guard generation == self.loadGeneration else { return }
            self.summary = res
            self.hasFetchedData = true
            if let snapshot = WidgetSnapshotBuilder.status(res) {
                WidgetDataStore.shared.saveStatusSnapshot(snapshot)
            }
        }
    }
}
