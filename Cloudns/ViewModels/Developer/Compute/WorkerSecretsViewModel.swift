import Combine
import Foundation
import SwiftUI

@MainActor
class WorkerSecretsViewModel: BaseLoadableViewModel {
    let accountId: String
    let scriptName: String
    private let workerService: WorkerServiceProtocol

    @Published var selectedTab: String = "variables" // "variables" | "secrets"
    @Published var plainVariables: [WorkerBinding] = []
    @Published var secrets: [WorkerSecret] = []
    @Published var allBindings: [WorkerBinding] = []
    @Published var searchText: String = ""

    init(accountId: String, scriptName: String, workerService: WorkerServiceProtocol = WorkerService.shared) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.workerService = workerService
        super.init()
    }

    var filteredVariables: [WorkerBinding] {
        if searchText.isEmpty { return plainVariables }
        return plainVariables.filter { $0.name.localizedStandardContains(searchText) || ($0.text?.localizedStandardContains(searchText) ?? false) }
    }

    var filteredSecrets: [WorkerSecret] {
        if searchText.isEmpty { return secrets }
        return secrets.filter { $0.name.localizedStandardContains(searchText) }
    }

    var resourceBindings: [WorkerBinding] {
        allBindings.filter { $0.type != "secret_text" && $0.type != "plain_text" }
    }

    func fetchSecrets() async {
        await executeLoadingTask {
            async let fetchedSecrets = self.workerService.getWorkerSecrets(accountId: self.accountId, scriptName: self.scriptName)
            async let fetchedBindings = self.workerService.getWorkerBindings(accountId: self.accountId, scriptName: self.scriptName)

            let (secList, bindList) = try await (fetchedSecrets, fetchedBindings)
            self.secrets = secList
            self.allBindings = bindList
            self.plainVariables = bindList.filter { $0.type == "plain_text" }
        }
    }

    // All mutations below update local state only after Cloudflare confirms;
    // optimistic updates left phantom rows behind when the request failed.
    func saveResourceBinding(binding: WorkerBinding) async throws {
        var updated = allBindings.filter { $0.name != binding.name }
        updated.append(binding)
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation {
            self.allBindings = updated
        }
        await fetchSecrets()
    }

    func deleteResourceBinding(name: String) async throws {
        let updated = allBindings.filter { $0.name != name }
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation {
            self.allBindings = updated
        }
        await fetchSecrets()
    }

    func savePlainVariable(name: String, value: String) async throws {
        var updated = allBindings.filter { $0.name != name }
        let newVar = WorkerBinding(name: name, type: "plain_text", namespaceId: nil, bucketName: nil, databaseId: nil, text: value)
        updated.append(newVar)
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation {
            self.allBindings = updated
            self.plainVariables = updated.filter { $0.type == "plain_text" }
        }
        await fetchSecrets()
    }

    func deletePlainVariable(name: String) async throws {
        let updated = allBindings.filter { $0.name != name }
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation {
            self.allBindings = updated
            self.plainVariables = updated.filter { $0.type == "plain_text" }
        }
        await fetchSecrets()
    }

    func saveSecret(name: String, value: String) async throws {
        try await workerService.putWorkerSecret(accountId: accountId, scriptName: scriptName, name: name, text: value)
        withAnimation {
            if !self.secrets.contains(where: { $0.name == name }) {
                self.secrets.append(WorkerSecret(name: name, type: "secret_text"))
            }
        }
        await fetchSecrets()
    }

    func deleteSecret(name: String) async throws {
        // Remove only after Cloudflare confirms; a failure leaves the list unchanged.
        try await ConfirmedRemoval.remove(from: self, \.secrets, where: { $0.name == name }) {
            try await self.workerService.deleteWorkerSecret(accountId: self.accountId, scriptName: self.scriptName, name: name)
        }
        await fetchSecrets()
    }
}
