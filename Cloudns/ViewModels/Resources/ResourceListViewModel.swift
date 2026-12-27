import Combine
import Foundation

/// One loaded item of a `ResourceSpec` list.
struct ResourceItem: Identifiable, Equatable {
    let id: String
    let json: JSONValue
}

/// Loads, creates, updates and deletes the items of one `ResourceSpec`.
@MainActor
final class ResourceListViewModel: BaseLoadableViewModel {
    let spec: ResourceSpec
    @Published var items: [ResourceItem] = []
    @Published var choices: [String: [ResourceChoice]] = [:]
    @Published var isSaving = false

    init(spec: ResourceSpec) {
        self.spec = spec
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            let raw = try await self.spec.api.list()
            self.items = Self.items(from: raw, idPath: self.spec.idPath)
            if let loadChoices = self.spec.loadChoices {
                // Choices only fill pickers; a failure falls back to typing the value.
                self.choices = (try? await loadChoices()) ?? [:]
            }
        }
    }

    /// Wraps raw items with a stable id (the item's own id, or its position when it has none).
    nonisolated static func items(from raw: [JSONValue], idPath: String) -> [ResourceItem] {
        raw.enumerated().map { index, json in
            ResourceItem(id: json.text(at: idPath) ?? "item-\(index)", json: json)
        }
    }

    /// The choices for a field: fixed ones from the spec, otherwise the loaded ones.
    func choices(for field: ResourceField) -> [ResourceChoice] {
        if case .choice(let fixed) = field.kind, !fixed.isEmpty { return fixed }
        return choices[field.path] ?? []
    }

    /// Creates (`item == nil`) or updates an item. Returns an error message, or `nil` on success.
    func save(draft: ResourceDraft, item: ResourceItem?) async -> String? {
        let isNew = item == nil
        if !draft.invalidFields(spec.fields, isNew: isNew).isEmpty {
            return String(localized: "Some fields contain invalid JSON or numbers. Fix them and try again.")
        }
        let body = draft.body(spec.fields, isNew: isNew, fixed: spec.fixedBody,
                              changesOnly: !isNew && spec.updateSendsChangesOnly)
        return await perform {
            if let item {
                guard let update = self.spec.api.update else {
                    throw APIError.cloudflareError("This item cannot be edited here.")
                }
                try await update(item.id, body)
            } else {
                guard let create = self.spec.api.create else {
                    throw APIError.cloudflareError("This item cannot be created here.")
                }
                try await create(body)
            }
        }
    }

    func delete(_ item: ResourceItem) async -> String? {
        await perform {
            guard let delete = self.spec.api.delete else {
                throw APIError.cloudflareError("This item cannot be deleted here.")
            }
            try await delete(item.id)
        }
    }

    private func perform(_ action: () async throws -> Void) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            try await action()
            await load()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}
