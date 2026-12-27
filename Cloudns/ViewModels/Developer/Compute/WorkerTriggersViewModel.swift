import Combine
import Foundation
import SwiftUI

@MainActor
final class WorkerTriggersViewModel: BaseLoadableViewModel {
    let accountId: String
    let scriptName: String
    private let workerService: WorkerServiceProtocol

    @Published var schedules: [WorkerSchedule] = []
    /// Schedules are replaced as a whole set; never write from the empty
    /// state a failed load leaves behind.
    private var hasLoadedSchedules = false

    init(accountId: String, scriptName: String, workerService: WorkerServiceProtocol = WorkerService.shared) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.workerService = workerService
        super.init()
    }

    func fetchSchedules() async {
        await executeLoadingTask {
            self.schedules = try await self.workerService.getWorkerSchedules(accountId: self.accountId, scriptName: self.scriptName)
            self.hasLoadedSchedules = true
        }
    }

    func addSchedule(cron: String) async throws {
        guard hasLoadedSchedules else {
            throw APIError.cloudflareError("Schedules have not loaded yet. Refresh and try again.")
        }
        var currentCrons = schedules.map(\.cron)
        let trimmed = cron.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !currentCrons.contains(trimmed) else { return }
        currentCrons.append(trimmed)
        try await workerService.putWorkerSchedules(accountId: accountId, scriptName: scriptName, crons: currentCrons)
        await fetchSchedules()
    }

    func deleteSchedule(cron: String) async throws {
        guard hasLoadedSchedules else {
            throw APIError.cloudflareError("Schedules have not loaded yet. Refresh and try again.")
        }
        let updatedCrons = schedules.map(\.cron).filter { $0 != cron }
        try await workerService.putWorkerSchedules(accountId: accountId, scriptName: scriptName, crons: updatedCrons)
        await fetchSchedules()
    }
}
