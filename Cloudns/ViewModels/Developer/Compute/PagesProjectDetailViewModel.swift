import Combine
import Foundation
import SwiftUI

@MainActor
final class PagesProjectDetailViewModel: BaseLoadableViewModel {
    let accountId: String
    @Published private(set) var project: PagesProject
    private let pagesService: PagesServiceProtocol

    @Published var deployments: [PagesDeployment] = []
    @Published var domains: [PagesDomain] = []
    @Published var domainsError: String?

    init(accountId: String, project: PagesProject, pagesService: PagesServiceProtocol = PagesService.shared) {
        self.accountId = accountId
        self.project = project
        self.pagesService = pagesService
        super.init()
    }

    func fetchProjectDetails() async {
        await executeLoadingTask {
            async let fetchProject = (try? await self.pagesService.getPagesProject(accountId: self.accountId, projectName: self.project.name))
            async let fetchDeps = self.pagesService.getPagesDeployments(accountId: self.accountId, projectName: self.project.name)
            async let fetchDoms = self.fetchDomainsResult()

            let (freshProject, deps, doms) = await (fetchProject, try fetchDeps, fetchDoms)
            if let freshProject { self.project = freshProject }
            self.deployments = deps
            switch doms {
            case .success(let loaded):
                self.domains = loaded
                self.domainsError = nil
            case .failure(let error):
                self.domainsError = error.localizedDescription
            }
        }
    }

    private func fetchDomainsResult() async -> Result<[PagesDomain], Error> {
        do {
            return .success(try await pagesService.getPagesDomains(
                accountId: accountId, projectName: project.name
            ))
        } catch {
            return .failure(error)
        }
    }

    func connectSource(draft: PagesSourceDraft) async throws {
        try await pagesService.connectPagesSource(accountId: accountId, projectName: project.name, draft: draft)
        await fetchProjectDetails()
    }

    func disconnectSource() async throws {
        try await pagesService.disconnectPagesSource(accountId: accountId, projectName: project.name)
        await fetchProjectDetails()
    }

    @discardableResult
    func triggerDeployment(branch: String?) async throws -> PagesDeployment {
        let deployment = try await pagesService.createPagesDeployment(
            accountId: accountId, projectName: project.name, branch: branch)
        await fetchProjectDetails()
        return deployment
    }

    func addDomain(name: String) async throws {
        try await pagesService.addPagesDomain(accountId: accountId, projectName: project.name, domain: name)
        await fetchProjectDetails()
    }

    func deleteDomain(name: String) async throws {
        try await pagesService.deletePagesDomain(accountId: accountId, projectName: project.name, domain: name)
        await fetchProjectDetails()
    }

    func rollbackDeployment(id: String) async throws {
        try await pagesService.rollbackPagesDeployment(accountId: accountId, projectName: project.name, deploymentId: id)
        await fetchProjectDetails()
    }

    func retryDeployment(id: String) async throws {
        try await pagesService.retryPagesDeployment(accountId: accountId, projectName: project.name, deploymentId: id)
        await fetchProjectDetails()
    }

    func deleteDeployment(id: String) async throws {
        try await pagesService.deletePagesDeployment(accountId: accountId, projectName: project.name, deploymentId: id)
        await fetchProjectDetails()
    }
}
