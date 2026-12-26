import Combine
import Foundation
import SwiftUI

@MainActor
final class CloudflareStatusViewModel: BaseLoadableViewModel {
    @Published var summary: CFStatusSummary?

    private let statusService: CloudflareStatusServiceProtocol

    init(statusService: CloudflareStatusServiceProtocol = CloudflareStatusService.shared) {
        self.statusService = statusService
        super.init()
    }

    func fetchStatus() async {
        await executeLoadingTask {
            let res = try await self.statusService.fetchCloudflareStatus()
            self.summary = res
            self.hasFetchedData = true
            if let snapshot = WidgetSnapshotBuilder.status(res) {
                WidgetDataStore.shared.saveStatusSnapshot(snapshot)
            }
        }
    }
}
