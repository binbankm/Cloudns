import Combine
import SwiftUI

// MARK: - Custom error assets

// Zone-level assets used by Custom Error rules (`serve_error` with `asset_name`).
// Docs: Custom Errors "Common API calls" + API `custom_pages/assets`:
//   GET/POST zones/{zone_id}/custom_pages/assets, GET/PUT/DELETE …/assets/{asset_name}.
// Name: letters, digits and underscores; cannot be changed after creation. PUT updates description and URL
// (the same URL makes Cloudflare fetch the page again).

struct CustomErrorAsset: Codable, Identifiable, Equatable, Sendable {
    var name: String
    var description: String?
    var url: String?
    var lastUpdated: String?
    var sizeBytes: Int?

    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, description, url
        case lastUpdated = "last_updated"
        case sizeBytes = "size_bytes"
    }
}

struct CustomErrorAssetDraft: Equatable, Sendable {
    var name = ""
    var description = ""
    var url = ""

    init() {}

    init(asset: CustomErrorAsset) {
        name = asset.name
        description = asset.description ?? ""
        url = asset.url ?? ""
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    var trimmedURL: String { url.trimmingCharacters(in: .whitespaces) }

    /// Documented: only letters (A-Z, a-z), numbers (0-9) and underscores.
    static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy {
            ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122)
                || ($0.value >= 48 && $0.value <= 57) || $0 == "_"
        }
    }

    static func isValidURL(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "https" || scheme == "http") && url.host?.isEmpty == false
    }

    var isValid: Bool { Self.isValidName(trimmedName) && Self.isValidURL(trimmedURL) }

    func createBody() -> [String: Any] {
        ["name": trimmedName, "description": description.trimmingCharacters(in: .whitespaces), "url": trimmedURL]
    }

    func updateBody() -> [String: Any] {
        ["description": description.trimmingCharacters(in: .whitespaces), "url": trimmedURL]
    }
}

protocol CustomErrorAssetServiceProtocol: Sendable {
    func list(zoneId: String) async throws -> [CustomErrorAsset]
    func create(zoneId: String, body: [String: Any]) async throws -> CustomErrorAsset
    func update(zoneId: String, name: String, body: [String: Any]) async throws -> CustomErrorAsset
    func delete(zoneId: String, name: String) async throws
}

final class CustomErrorAssetService: CustomErrorAssetServiceProtocol {
    static let shared = CustomErrorAssetService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    func list(zoneId: String) async throws -> [CustomErrorAsset] {
        try await PaginatedFetch.allPages(path: "zones/\(zoneId)/custom_pages/assets", perPage: 50)
    }

    func create(zoneId: String, body: [String: Any]) async throws -> CustomErrorAsset {
        try await send(path: "zones/\(zoneId)/custom_pages/assets", method: "POST", body: body)
    }

    func update(zoneId: String, name: String, body: [String: Any]) async throws -> CustomErrorAsset {
        try await send(path: "zones/\(zoneId)/custom_pages/assets/\(name)", method: "PUT", body: body)
    }

    func delete(zoneId: String, name: String) async throws {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/custom_pages/assets/\(name)", method: "DELETE")
        let (_, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
    }

    private func send(path: String, method: String, body: [String: Any]) async throws -> CustomErrorAsset {
        let data = try JSONSerialization.data(withJSONObject: body)
        let request = try factory.createAuthenticatedRequest(path: path, method: method, body: data)
        let (asset, _): (CustomErrorAsset?, ResultInfo?) = try await client.performRequest(request)
        guard let asset else { throw APIError.cloudflareError("Failed to save the custom error asset.") }
        return asset
    }
}

@MainActor
final class CustomErrorAssetsViewModel: ObservableObject {
    @Published var assets: [CustomErrorAsset] = []
    @Published var isLoading = false
    @Published var hasFetchedData = false
    @Published var errorMessage: String?

    private let service: CustomErrorAssetServiceProtocol

    init(service: CustomErrorAssetServiceProtocol = CustomErrorAssetService.shared) {
        self.service = service
    }

    func load(zoneId: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            assets = try await service.list(zoneId: zoneId)
            errorMessage = nil
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
        }
        hasFetchedData = true
    }

    func save(zoneId: String, draft: CustomErrorAssetDraft, existing: CustomErrorAsset?) async throws {
        if let existing {
            let saved = try await service.update(zoneId: zoneId, name: existing.name, body: draft.updateBody())
            if let index = assets.firstIndex(where: { $0.name == existing.name }) { assets[index] = saved }
        } else {
            let saved = try await service.create(zoneId: zoneId, body: draft.createBody())
            assets.append(saved)
        }
    }

    /// Deletes first; the row is removed only after Cloudflare confirms.
    func delete(zoneId: String, asset: CustomErrorAsset) async -> Bool {
        do {
            try await service.delete(zoneId: zoneId, name: asset.name)
            assets.removeAll { $0.name == asset.name }
            return true
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            HapticManager.notification(.error)
            return false
        }
    }
}

struct CustomErrorAssetsView: View {
    let zoneId: String

    @StateObject private var viewModel = CustomErrorAssetsViewModel()
    @State private var editing: CustomErrorAsset?
    @State private var showingCreate = false
    @State private var pending = PendingDeletion<CustomErrorAsset>()

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load(zoneId: zoneId) }) {
            if let error = viewModel.errorMessage, !error.isEmpty, !viewModel.assets.isEmpty {
                PlanAwareErrorSection(message: error)
            }
            if !viewModel.assets.isEmpty {
                UnifiedCardSection(title: Text("Assets (\(viewModel.assets.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardRows(items: viewModel.assets) { asset in
                        Button { editing = asset } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                CustomErrorAssetRow(asset: asset)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary)
                        .accessibilityActions {
                            Button("Delete", role: .destructive) { pending.request(asset) }
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(asset.name, toast: "Asset Name Copied")
                            } label: {
                                Label("Copy Name", systemImage: AppSymbol.copy)
                            }
                            Button(role: .destructive) {
                                pending.request(asset)
                            } label: {
                                Label("Delete", systemImage: AppSymbol.delete)
                            }
                        }
                    }
                }, footer: {
                    FeatureFooter(text: "Use an asset in a Custom Error rule by its name.")
                })
            }
        }
        .navigationTitle("Custom Error Assets")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading…",
            error: viewModel.assets.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.assets.isEmpty,
            empty: EmptyStateConfig(
                title: "No Assets",
                systemImage: AppSymbol.customErrors,
                description: "Cloudflare fetches and stores an error page from your URL, so it can be served even when your origin is down.",
                actionTitle: "Add Asset",
                action: { showingCreate = true }
            ),
            onRetry: { Task { await viewModel.load(zoneId: zoneId) } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingCreate = true } label: { Image(systemName: AppSymbol.add) }
                    .accessibilityLabel("Add Asset")
            }
        }
        .sheet(isPresented: $showingCreate) {
            CustomErrorAssetEditSheet(zoneId: zoneId, viewModel: viewModel, asset: nil)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $editing) { asset in
            CustomErrorAssetEditSheet(zoneId: zoneId, viewModel: viewModel, asset: asset)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Asset", isPresented: $pending.isPresented, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let asset = pending.confirm() else { return }
                Task {
                    if await viewModel.delete(zoneId: zoneId, asset: asset) {
                        ToastManager.shared.showSuccess("Asset Deleted")
                    }
                }
            }
            Button("Cancel", role: .cancel) { pending.cancel() }
        } message: {
            Text("Custom Error rules that use this asset will stop working.")
        }
        .task {
            if !viewModel.hasFetchedData { await viewModel.load(zoneId: zoneId) }
        }
    }
}

private struct CustomErrorAssetRow: View {
    let asset: CustomErrorAsset

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
            IconListRow(
                title: Text(verbatim: asset.name),
                subtitle: asset.description.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) },
                systemImage: AppSymbol.fileText
            ) {
                if let size = asset.sizeBytes {
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                        .capsuleBadge(.neutral)
                }
            }
            if let url = asset.url {
                Text(verbatim: url)
                    .font(DesignTokens.Typography.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            }
        }
    }
}

struct CustomErrorAssetEditSheet: View {
    let zoneId: String
    @ObservedObject var viewModel: CustomErrorAssetsViewModel
    let asset: CustomErrorAsset?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CustomErrorAssetDraft

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false
    @State private var errorMessage: String?

    init(zoneId: String, viewModel: CustomErrorAssetsViewModel, asset: CustomErrorAsset?) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        self.asset = asset
        _draft = State(initialValue: asset.map(CustomErrorAssetDraft.init(asset:)) ?? CustomErrorAssetDraft())
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Name", text: $draft.name,
                            prompt: String(localized: "e.g. maintenance_page"), isTechnical: true
                        )
                        .disabled(asset != nil)
                    }
                } footer: {
                    FeatureFooter(text: "Letters, numbers and underscores only. The name cannot be changed later.")
                }
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Source URL", text: $draft.url,
                            prompt: "https://example.com/errors/500.html", keyboard: .URL, isTechnical: true
                        )
                    }
                } footer: {
                    FeatureFooter(text: "Cloudflare downloads the page and its resources from this URL. Saving the same URL fetches it again.")
                }
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Description", text: $draft.description,
                        prompt: String(localized: "Optional")
                    )
                }
                if let errorMessage = errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(asset == nil ? LocalizedStringKey("New Asset") : LocalizedStringKey("Edit Asset"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save").fontWeight(DesignTokens.Weight.semibold) }
                    }
                    .disabled(!draft.isValid || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await viewModel.save(zoneId: zoneId, draft: draft, existing: asset)
                ToastManager.shared.showSuccess(asset == nil ? LocalizedStringKey("Asset Added") : LocalizedStringKey("Asset Updated"))
                dismiss()
            } catch {
                HapticManager.notification(.error)
                errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            }
            isSaving = false
        }
    }
}
