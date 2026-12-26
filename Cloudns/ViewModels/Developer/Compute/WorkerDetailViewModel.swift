import Combine
import Foundation
import SwiftUI

@MainActor
final class WorkerDetailViewModel: BaseLoadableViewModel {
    let accountId: String
    @Published var worker: WorkerScript
    private let workerService: WorkerServiceProtocol

    @Published var scriptResult: WorkerScriptContentResult?
    @Published var modules: [WorkerModuleItem] = []
    @Published var selectedModule: WorkerModuleItem?
    @Published var scriptContent: String = ""
    @Published var bindings: [WorkerBinding] = []
    @Published var subdomain: WorkerSubdomain?
    @Published var accountSubdomain: String?
    @Published var schedules: [WorkerSchedule] = []
    @Published var isSubdomainUpdating = false
    @Published var isDeploying = false

    init(accountId: String, worker: WorkerScript, workerService: WorkerServiceProtocol = WorkerService.shared) {
        self.accountId = accountId
        self.worker = worker
        self.workerService = workerService
        super.init()
    }

    func selectModule(_ module: WorkerModuleItem) {
        self.selectedModule = module
    }

    func fetchDetails() async {
        await executeLoadingTask {
            async let fetchCode = self.workerService.getWorkerContent(accountId: self.accountId, scriptName: self.worker.id)
            async let fetchBindings = (try? await self.workerService.getWorkerBindings(accountId: self.accountId, scriptName: self.worker.id)) ?? []
            async let fetchSub = (try? await self.workerService.getWorkerSubdomain(accountId: self.accountId, scriptName: self.worker.id))
            async let fetchAccountSub = (try? await self.workerService.getWorkersAccountSubdomain(accountId: self.accountId))
            async let fetchSched = (try? await self.workerService.getWorkerSchedules(accountId: self.accountId, scriptName: self.worker.id)) ?? []
            async let fetchWorkers = (try? await self.workerService.listWorkers(accountId: self.accountId)) ?? []

            let (result, b, sub, accountSub, sched, workersList) = await (try fetchCode, fetchBindings, fetchSub, fetchAccountSub, fetchSched, fetchWorkers)
            self.scriptResult = result
            self.scriptContent = result.rawCode
            self.modules = result.modules
            self.selectedModule = result.modules.first(where: { $0.isMain }) ?? result.modules.first
            self.bindings = b
            self.subdomain = sub
            self.accountSubdomain = accountSub
            self.schedules = sched

            if let latestWorker = workersList.first(where: { $0.id == self.worker.id }) {
                self.worker = latestWorker
            }
        }
    }

    /// Real workers.dev URL when enabled and the account subdomain is known; nil otherwise
    /// (never guessed as `<script>.workers.dev`, which does not resolve).
    var workersDevURL: String? {
        guard subdomain?.enabled == true, let accountSubdomain, !accountSubdomain.isEmpty else { return nil }
        return "https://\(worker.id).\(accountSubdomain).workers.dev"
    }

    func toggleSubdomain(enabled: Bool) async {
        isSubdomainUpdating = true
        do {
            try await workerService.setWorkerSubdomain(accountId: accountId, scriptName: worker.id, enabled: enabled)
            // Reflect the confirmed write even if the re-read fails; assigning the
            // failed re-read (nil) used to make the whole section disappear.
            if let refreshed = try? await workerService.getWorkerSubdomain(accountId: accountId, scriptName: worker.id) {
                self.subdomain = refreshed
            } else if let current = self.subdomain {
                self.subdomain = WorkerSubdomain(id: current.id, enabled: enabled)
            }
        } catch {
            reportActionError(error)
        }
        isSubdomainUpdating = false
    }

    /// Whether the loaded script can be safely saved from the in-app editor.
    var canSaveScript: Bool {
        guard let result = scriptResult else { return false }
        return !result.hasBinaryModules && result.mainModuleName != nil && !result.modules.isEmpty
    }

    /// Saves edited module code (module name → code). Untouched modules, bindings and
    /// compatibility settings are preserved (uses `PUT .../content`).
    func deployScript(editedModules: [String: String]) async throws {
        guard let result = scriptResult else {
            throw APIError.cloudflareError(String(localized: "Worker source has not been loaded yet."))
        }
        isDeploying = true
        defer { isDeploying = false }
        try await workerService.updateWorkerScriptContent(
            accountId: accountId,
            scriptName: worker.id,
            content: result,
            editedModules: editedModules
        )
        await fetchDetails()
    }
}
