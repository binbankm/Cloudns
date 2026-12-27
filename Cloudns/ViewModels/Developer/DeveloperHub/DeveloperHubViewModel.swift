import Combine
import Foundation
import SwiftUI

/// Resolves the selected account for the Platform hub. The hub itself only
/// navigates; each destination loads its own data, so no resource lists are
/// fetched (or cached) here.
@MainActor
final class DeveloperHubViewModel: BaseLoadableViewModel {
    private let zoneService: ZoneServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    @Published var accounts: [Account] = []
    @Published var selectedAccount: Account?

    init(zoneService: ZoneServiceProtocol = ZoneService.shared) {
        self.zoneService = zoneService
        super.init()

        NotificationCenter.default.publisher(for: .cloudflareAccountChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resetState()
                    await self?.fetchOverview(isRefresh: true)
                }
            }
            .store(in: &cancellables)
    }

    func resetState() {
        accounts = []
        selectedAccount = nil
        resetLoadingState()
    }

    func fetchOverview(isRefresh: Bool = false) async {
        if !isRefresh && selectedAccount != nil && !isStale { return }

        await executeLoadingTask(clearError: true) {
            do {
                let fetchedAccounts = try await self.zoneService.getAccounts()
                if !fetchedAccounts.isEmpty {
                    self.accounts = fetchedAccounts
                    self.selectedAccount = CloudflareAccountSelection.resolve(
                        fetchedAccounts,
                        storedId: CloudflareAccountSelection.storedAccountId()
                    )
                }
            } catch {
                // Fall through to the zone-derived account below; only surface
                // the error when neither path resolves an account.
                if self.selectedAccount == nil {
                    let zones = (try? await self.zoneService.getZones().0) ?? []
                    if let zoneAccount = zones.first?.account {
                        self.selectedAccount = Account(
                            id: zoneAccount.id,
                            name: zoneAccount.name ?? String(localized: "Cloudflare Account")
                        )
                    } else {
                        throw error
                    }
                }
            }

            if self.selectedAccount == nil {
                let zones = (try? await self.zoneService.getZones().0) ?? []
                if let zoneAccount = zones.first?.account {
                    self.selectedAccount = Account(
                        id: zoneAccount.id,
                        name: zoneAccount.name ?? String(localized: "Cloudflare Account")
                    )
                }
            }

            guard self.selectedAccount != nil else {
                throw NSError(
                    domain: "DeveloperHub", code: -1,
                    userInfo: [
                        NSLocalizedDescriptionKey: String(
                            localized: "No Cloudflare account is selected. Choose an account and try again."
                        )
                    ]
                )
            }
            self.lastFetchTime = Date()
        }
    }
}
