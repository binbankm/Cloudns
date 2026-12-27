import Combine
import Foundation
import SwiftUI

@MainActor
class WorkerSecretsViewModel: BaseLoadableViewModel {
    let accountId: String
    let scriptName: String
    private let workerService: WorkerServiceProtocol

    @Published var plainVariables: [WorkerBinding] = []
    @Published var secrets: [WorkerSecret] = []
    @Published var allBindings: [WorkerBinding] = []
    /// True only after bindings were actually read. Binding writes replace
    /// the whole list, so they must never start from the initial empty
    /// state left behind by a failed load.
    private(set) var hasLoadedBindings = false

    init(accountId: String, scriptName: String, workerService: WorkerServiceProtocol = WorkerService.shared) {
        self.accountId = accountId
        self.scriptName = scriptName
        self.workerService = workerService
        super.init()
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
            self.hasLoadedBindings = true
            self.plainVariables = bindList.filter { $0.type == "plain_text" }
        }
    }

    // All mutations below update local state only after Cloudflare confirms;
    // optimistic updates left phantom rows behind when the request failed.
    func saveResourceBinding(binding: WorkerBinding) async throws {
        try requireLoadedBindings()
        // Attach is create-only: reusing a name must not replace the
        // existing binding (of any type) silently.
        guard !allBindings.contains(where: { $0.name == binding.name }) else {
            throw APIError.cloudflareError("A binding named \(binding.name) already exists.")
        }
        var updated = allBindings.filter { $0.name != binding.name }
        updated.append(binding)
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation(DesignTokens.Motion.standard) {
            self.allBindings = updated
        }
        await fetchSecrets()
    }

    func deleteResourceBinding(name: String) async throws {
        try requireLoadedBindings()
        let updated = allBindings.filter { $0.name != name }
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation(DesignTokens.Motion.standard) {
            self.allBindings = updated
        }
        await fetchSecrets()
    }

    func savePlainVariable(name: String, value: String) async throws {
        try requireLoadedBindings()
        // Reusing a resource binding's name would silently convert it to
        // plain text and drop the resource.
        if let clash = allBindings.first(where: { $0.name == name }), clash.type != "plain_text" {
            throw APIError.cloudflareError(String(localized: "A \(clash.type) binding named \(name) already exists."))
        }
        var updated = allBindings.filter { $0.name != name }
        let newVar = WorkerBinding(name: name, type: "plain_text", namespaceId: nil, bucketName: nil, databaseId: nil, text: value)
        updated.append(newVar)
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation(DesignTokens.Motion.standard) {
            self.allBindings = updated
            self.plainVariables = updated.filter { $0.type == "plain_text" }
        }
        await fetchSecrets()
    }

    func deletePlainVariable(name: String) async throws {
        try requireLoadedBindings()
        let updated = allBindings.filter { $0.name != name }
        try await workerService.patchWorkerBindings(accountId: accountId, scriptName: scriptName, bindings: updated)
        withAnimation(DesignTokens.Motion.standard) {
            self.allBindings = updated
            self.plainVariables = updated.filter { $0.type == "plain_text" }
        }
        await fetchSecrets()
    }

    func saveSecret(name: String, value: String) async throws {
        try requireLoadedBindings()
        if let clash = allBindings.first(where: { $0.name == name }), clash.type != "secret_text" {
            throw APIError.cloudflareError(String(localized: "A \(clash.type) binding named \(name) already exists."))
        }
        try await workerService.putWorkerSecret(accountId: accountId, scriptName: scriptName, name: name, text: value)
        withAnimation(DesignTokens.Motion.standard) {
            if !self.secrets.contains(where: { $0.name == name }) {
                self.secrets.append(WorkerSecret(name: name, type: "secret_text"))
            }
        }
        await fetchSecrets()
    }

    /// The shared editor's save: `wasSecret` is `nil` when adding, otherwise
    /// the type the entry had when the sheet opened.
    func saveVariableOrSecret(name: String, value: String, isSecret: Bool, wasSecret: Bool?) async throws {
        if let wasSecret, wasSecret != isSecret {
            try await convertVariableOrSecret(name: name, value: value, toSecret: isSecret)
        } else if isSecret {
            try await saveSecret(name: name, value: value)
        } else {
            try await savePlainVariable(name: name, value: value)
        }
    }

    /// Variable ↔ secret conversion as ONE bindings PATCH that swaps the
    /// entry's type in the whole binding list (`secret_text` with its value,
    /// or `plain_text`). The old delete-then-create order destroyed the old
    /// entry first — a failed create then left nothing behind, and a deleted
    /// secret's old value is unrecoverable. Here nothing is deleted up
    /// front: if the PATCH fails, the original entry is untouched and the
    /// sheet keeps the typed value for a retry.
    private func convertVariableOrSecret(name: String, value: String, toSecret: Bool) async throws {
        try requireLoadedBindings()
        // Converting must not swallow a resource binding that happens to
        // share the name (same guard as the plain/secret saves).
        if let clash = allBindings.first(where: { $0.name == name }),
           clash.type != "plain_text", clash.type != "secret_text" {
            throw APIError.cloudflareError(String(localized: "A \(clash.type) binding named \(name) already exists."))
        }
        var updated = allBindings.filter { $0.name != name }
        updated.append(WorkerBinding(
            name: name, type: toSecret ? "secret_text" : "plain_text",
            namespaceId: nil, bucketName: nil, databaseId: nil, text: value
        ))
        do {
            try await workerService.patchWorkerBindings(
                accountId: accountId, scriptName: scriptName, bindings: updated
            )
        } catch {
            // Nothing was deleted, so say so: the user must not re-create
            // (or assume the old secret is gone) after a failed conversion.
            throw APIError.cloudflareError(String(localized:
                "Conversion failed; the original entry was kept unchanged. \(APIError.formatCloudflareError(error.localizedDescription))"))
        }
        withAnimation(DesignTokens.Motion.standard) {
            // Never keep a secret's value in local state: the settings
            // payload sends a valueless secret as `inherit`, like the GET.
            self.allBindings = updated.map { binding in
                guard binding.name == name, toSecret else { return binding }
                return WorkerBinding(name: name, type: "secret_text", namespaceId: nil,
                                     bucketName: nil, databaseId: nil, text: nil)
            }
            self.plainVariables = self.allBindings.filter { $0.type == "plain_text" }
            self.secrets = toSecret
                ? self.secrets.filter { $0.name != name } + [WorkerSecret(name: name, type: "secret_text")]
                : self.secrets.filter { $0.name != name }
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

    private func requireLoadedBindings() throws {
        guard hasLoadedBindings else {
            throw APIError.cloudflareError("Bindings have not loaded yet. Refresh and try again.")
        }
    }
}
