import Combine
import Foundation
import SwiftUI

@MainActor
final class WorkersViewModel: BaseLoadableViewModel {
    let accountId: String
    private let workerService: WorkerServiceProtocol
    private let pagesService: PagesServiceProtocol

    @Published var workers: [WorkerScript] = []
    @Published var pages: [PagesProject] = []
    @Published var selectedSegment = 0 // 0: Workers, 1: Pages
    @Published var searchText = ""

    init(
        accountId: String,
        workerService: WorkerServiceProtocol = WorkerService.shared,
        pagesService: PagesServiceProtocol = PagesService.shared
    ) {
        self.accountId = accountId
        self.workerService = workerService
        self.pagesService = pagesService
        super.init()
    }

    var filteredWorkers: [WorkerScript] {
        if searchText.isEmpty { return workers }
        return workers.filter { $0.id.localizedStandardContains(searchText) }
    }

    var filteredPages: [PagesProject] {
        if searchText.isEmpty { return pages }
        return pages.filter { $0.name.localizedStandardContains(searchText) }
    }

    func fetchData() async {
        await executeLoadingTask {
            async let fetchW = self.workerService.listWorkers(accountId: self.accountId)
            async let fetchP = self.pagesService.listPagesProjects(accountId: self.accountId)

            let (w, p) = try await (fetchW, fetchP)
            self.workers = w
            self.pages = p

            if let firstWorker = w.first {
                WidgetDataStore.shared.syncWorkerWithAnalytics(script: firstWorker, accountId: self.accountId)
            }
            if let firstPage = p.first {
                WidgetDataStore.shared.syncPagesWithAnalytics(project: firstPage, accountId: self.accountId)
            }
        }
    }

    func createWorker(name: String, code: String) async throws {
        // Upload is a PUT: creating over an existing name would replace that
        // Worker's code. Check against a fresh list first.
        let existing = try await workerService.listWorkers(accountId: accountId)
        guard !existing.contains(where: { $0.id == name }) else {
            throw APIError.cloudflareError(String(localized: "A Worker named \(name) already exists."))
        }
        try await workerService.uploadWorkerScript(accountId: accountId, scriptName: name, code: code, isModule: true)
        await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("dashboard_overview_snapshot"))
        NotificationCenter.default.post(name: .developerResourceMutated, object: nil)
        await fetchData()
    }

    func deleteWorker(name: String) async {
        do {
            try await workerService.deleteWorker(accountId: accountId, scriptName: name)
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("dashboard_overview_snapshot"))
            NotificationCenter.default.post(name: .developerResourceMutated, object: nil)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }

    func createPagesProject(name: String, branch: String) async throws {
        _ = try await pagesService.createPagesProject(accountId: accountId, name: name, productionBranch: branch)
        await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("dashboard_overview_snapshot"))
        NotificationCenter.default.post(name: .developerResourceMutated, object: nil)
        await fetchData()
    }

    func deletePagesProject(name: String) async {
        do {
            try await pagesService.deletePagesProject(accountId: accountId, projectName: name)
            await SWRCacheStore.shared.remove(forKey: SWRCacheStore.accountScopedKey("dashboard_overview_snapshot"))
            NotificationCenter.default.post(name: .developerResourceMutated, object: nil)
            await fetchData()
        } catch {
            reportActionError(error)
        }
    }
}
