import Foundation

// MARK: - DashboardCard

/// The four overview cards. Each one loads, fails and retries on its own.
enum DashboardCard: String, CaseIterable, Hashable, Sendable {
    case zones
    case compute
    case storage
    case tunnels

    /// Cards that need a Cloudflare account ID.
    nonisolated static let accountScoped: [DashboardCard] = [.compute, .storage, .tunnels]
}

// MARK: - DashboardCardOutcome

enum DashboardCardOutcome {
    /// The first error among the requests behind a card, `nil` when all of them succeeded.
    nonisolated static func firstError(_ messages: [String?]) -> String? {
        messages.lazy.compactMap { $0 }.first { !$0.isEmpty }
    }
}

extension Result where Failure == Error {
    /// Readable Cloudflare error text for a failed request, `nil` on success or cancellation.
    nonisolated var failureMessage: String? {
        guard case .failure(let error) = self, !(error is CancellationError) else { return nil }
        return APIError.formatCloudflareError(error.localizedDescription)
    }
}
