import Combine
import Foundation
import SwiftUI

@MainActor
public protocol LoadableViewModelProtocol: ObservableObject {
    var isLoading: Bool { get set }
    var hasFetchedData: Bool { get set }
    var errorMessage: String? { get set }
}

@MainActor
open class BaseLoadableViewModel: ObservableObject, LoadableViewModelProtocol {
    @Published public var isLoading: Bool = false
    @Published public var hasFetchedData: Bool = false
    @Published public var errorMessage: String? {
        didSet {
            if errorMessage != nil { actionFailureCount += 1 }
        }
    }

    public var lastFetchTime: Date?
    /// Counts recorded failures (`errorMessage` set or `reportActionError` called).
    /// Used by `succeeded(_:)` so views only confirm actions that really worked.
    public private(set) var actionFailureCount = 0

    public var isStale: Bool {
        guard let last = lastFetchTime else { return true }
        return Date().timeIntervalSince(last) > 180
    }

    public init() {}

    public func executeLoadingTask(
        clearError: Bool = true,
        action: () async throws -> Void
    ) async {
        isLoading = true
        if clearError {
            errorMessage = nil
        }

        do {
            try Task.checkCancellation()
            try await action()
            self.lastFetchTime = Date()
        } catch is CancellationError {
            // Task was cancelled by SwiftUI lifecycle or manual cancellation; do not treat as an error
        } catch {
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
        }

        hasFetchedData = true
        isLoading = false
    }

    /// Surfaces a failed user action (delete / toggle / save) as an error toast without
    /// replacing the already-loaded content with a full-screen error state.
    public func reportActionError(_ error: Error) {
        if error is CancellationError { return }
        actionFailureCount += 1
        let message = APIError.formatCloudflareError(error.localizedDescription)
        ToastManager.shared.showError(raw: message)
    }

    /// Surfaces a user action that could not even start (missing account ID, stale row index …)
    /// instead of returning silently, and counts it as a failure for `succeeded(_:)`.
    public func reportActionFailure(_ message: String) {
        actionFailureCount += 1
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
        let before = actionFailureCount
        await action()
        return actionFailureCount == before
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
        let initialEmail = UserDefaults.standard.string(forKey: AppStorageKey.activeAccountEmail) ?? ""
        let scopedKey = SWRCacheStore.accountScopedKey(cacheKey)

        if let cached = await SWRCacheStore.shared.get(forKey: scopedKey, as: targetType) {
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
            guard currentEmail == initialEmail && !currentEmail.isEmpty else {
                self.isLoading = false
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
            if currentEmail == initialEmail && !self.hasFetchedData {
                self.errorMessage = APIError.formatCloudflareError(error.localizedDescription)
            }
        }
        self.isLoading = false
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
