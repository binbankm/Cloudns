import Combine
import Foundation
import SwiftUI

@MainActor
public protocol LoadableViewModelProtocol: ObservableObject {
    var isLoading: Bool { get set }
    var hasFetchedData: Bool { get set }
    var errorMessage: String? { get set }
}

/// Which `succeeded(_:)` actions are on the current task's stack, so a failure
/// is attributed to the action that caused it — not to an unrelated action
/// running concurrently on the same view model.
private enum ActionFailureContext {
    @TaskLocal static var actionIDs: [UUID] = []
}

@MainActor
open class BaseLoadableViewModel: ObservableObject, LoadableViewModelProtocol {
    @Published public var isLoading: Bool = false
    @Published public var hasFetchedData: Bool = false
    @Published public var errorMessage: String? {
        didSet {
            if errorMessage != nil { recordActionFailure() }
        }
    }

    public var lastFetchTime: Date?
    /// Counts recorded failures (`errorMessage` set or `reportActionError` called).
    /// Used by `succeeded(_:)` so views only confirm actions that really worked.
    public private(set) var actionFailureCount = 0
    private var failedActionIDs: Set<UUID> = []
    /// Latest `executeLoadingTask` / `executeSWR` run; older runs finishing
    /// late must not clear the newer run's loading/error state.
    private var loadGeneration = 0

    private func recordActionFailure() {
        actionFailureCount += 1
        for id in ActionFailureContext.actionIDs {
            failedActionIDs.insert(id)
        }
    }

    public var isStale: Bool {
        guard let last = lastFetchTime else { return true }
        return Date().timeIntervalSince(last) > 180
    }

    public init() {}

    public func executeLoadingTask(
        clearError: Bool = true,
        action: () async throws -> Void
    ) async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        if clearError {
            errorMessage = nil
        }

        do {
            try Task.checkCancellation()
            try await action()
            if generation == loadGeneration {
                self.lastFetchTime = Date()
            }
        } catch is CancellationError {
            // Task was cancelled by SwiftUI lifecycle or manual cancellation; do not treat as an error
        } catch {
            if generation == loadGeneration {
                errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            }
        }

        if generation == loadGeneration {
            hasFetchedData = true
            isLoading = false
        }
    }

    /// Surfaces a failed user action (delete / toggle / save) as an error toast without
    /// replacing the already-loaded content with a full-screen error state.
    public func reportActionError(_ error: Error) {
        if error is CancellationError { return }
        recordActionFailure()
        let message = APIError.formatCloudflareError(error.localizedDescription)
        ToastManager.shared.showError(raw: message)
    }

    /// Surfaces a user action that could not even start (missing account ID, stale row index …)
    /// instead of returning silently, and counts it as a failure for `succeeded(_:)`.
    public func reportActionFailure(_ message: String) {
        recordActionFailure()
        ToastManager.shared.showError(raw: message)
    }

    /// Item no longer at the expected position (list changed underneath the action).
    public static var staleItemMessage: String {
        String(localized: "This item changed or was removed. Refresh and try again.")
    }

    /// No account ID available for an account-scoped action.
    public static var missingAccountMessage: String {
        String(localized: "No Cloudflare account is selected. Choose an account and try again.")
    }

    /// Runs a user action and returns `true` only if it finished without recording a failure.
    /// Views show their success toast behind this check, so a failed delete or toggle never
    /// reports "done" next to the error message.
    public func succeeded(_ action: () async -> Void) async -> Bool {
        let id = UUID()
        await ActionFailureContext.$actionIDs.withValue(ActionFailureContext.actionIDs + [id]) {
            await action()
        }
        return failedActionIDs.remove(id) == nil
    }

    /// Starts a user write and shows `successToast` only when it finished without a failure
    /// (failures already surface through `errorMessage`). Used by switch and menu rows.
    func runWrite(successToast: LocalizedStringKey, _ write: @escaping () async -> Void) {
        Task {
            if await succeeded(write) {
                ToastManager.shared.showSuccess(successToast)
            }
        }
    }

    public func resetLoadingState() {
        loadGeneration += 1
        self.isLoading = false
        self.hasFetchedData = false
        self.errorMessage = nil
        self.lastFetchTime = nil
    }

    public func executeSWR<T: Codable & Sendable>(
        cacheKey: String,
        targetType: T.Type,
        onCached: @MainActor @Sendable @escaping (T) -> Void,
        fetcher: @Sendable @escaping () async throws -> T,
        onFresh: @MainActor @Sendable @escaping (T) -> Void
    ) async {
        loadGeneration += 1
        let generation = loadGeneration
        let initialEmail = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
        // Same login, different Cloudflare account must not share data either.
        let initialAccountId = CloudflareAccountSelection.storedAccountId()
        let scopedKey = SWRCacheStore.accountScopedKey(cacheKey)

        if let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: targetType),
           generation == loadGeneration {
            onCached(cached)
            self.hasFetchedData = true
        }

        if !self.hasFetchedData {
            self.isLoading = true
        }

        do {
            try Task.checkCancellation()
            let fresh = try await fetcher()

            let currentEmail = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
            guard generation == loadGeneration,
                  currentEmail == initialEmail && !currentEmail.isEmpty,
                  CloudflareAccountSelection.storedAccountId() == initialAccountId else {
                if generation == loadGeneration { self.isLoading = false }
                return
            }

            onFresh(fresh)
            self.hasFetchedData = true
            self.lastFetchTime = Date()
            self.errorMessage = nil
            await SWRCacheStore.shared.set(fresh, forKey: scopedKey)
        } catch is CancellationError {
            // Task was cancelled by SwiftUI lifecycle or manual cancellation; do not treat as an error
        } catch {
            let currentEmail = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
            if generation == loadGeneration, currentEmail == initialEmail && !self.hasFetchedData {
                self.errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            }
        }
        if generation == loadGeneration {
            self.isLoading = false
        }
    }

    public func executeSWR<T: Codable & Sendable>(
        cacheKey: String,
        onStale: @MainActor @Sendable @escaping (T) -> Void,
        fetcher: @Sendable @escaping () async throws -> T,
        onFresh: @MainActor @Sendable @escaping (T) -> Void
    ) async {
        await executeSWR(
            cacheKey: cacheKey,
            targetType: T.self,
            onCached: onStale,
            fetcher: fetcher,
            onFresh: onFresh
        )
    }
}
