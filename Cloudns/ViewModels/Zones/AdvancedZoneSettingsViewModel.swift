import Combine
import Foundation
import SwiftUI

/// Advanced zone page: pause Cloudflare on the site and remove the site from Cloudflare.
@MainActor
final class AdvancedZoneSettingsViewModel: ObservableObject {
    @Published private(set) var isPaused: Bool
    @Published private(set) var isUpdatingPause = false
    @Published private(set) var isDeleting = false
    /// Raw failure text for the error alert; `nil` hides it.
    @Published var errorMessage: String?

    private let zoneId: String
    private let zoneService: ZoneServiceProtocol

    init(zoneId: String, initialPaused: Bool, zoneService: ZoneServiceProtocol = ZoneService.shared) {
        self.zoneId = zoneId
        self.isPaused = initialPaused
        self.zoneService = zoneService
    }

    /// Re-reads the paused state so a change made elsewhere (quick actions, dashboard)
    /// is not shown stale — and never overwritten from a stale switch position.
    func refreshPaused() async {
        guard !isUpdatingPause, !isDeleting else { return }
        if let zone = try? await zoneService.getZoneDetails(zoneId: zoneId) {
            isPaused = zone.paused
        }
    }

    /// Pauses or resumes the proxy; the switch moves at once and goes back if Cloudflare refuses.
    func setPaused(_ paused: Bool) async {
        guard !isUpdatingPause else { return }
        isPaused = paused
        isUpdatingPause = true
        defer { isUpdatingPause = false }
        do {
            try await zoneService.pauseZone(zoneId: zoneId, paused: paused)
            NotificationCenter.default.post(name: .zoneUpdated, object: nil, userInfo: ["zoneId": zoneId])
            ToastManager.shared.showSuccess(paused ? "Cloudflare Paused" : "Cloudflare Resumed")
        } catch {
            isPaused = !paused
            errorMessage = error.localizedDescription
            HapticManager.error()
        }
    }

    /// Removes the zone; returns `true` when Cloudflare deleted it so the page can close.
    func deleteZone() async -> Bool {
        isDeleting = true
        defer { isDeleting = false }
        do {
            _ = try await zoneService.deleteZone(zoneId: zoneId)
            HapticManager.success()
            NotificationCenter.default.post(name: .zoneDeleted, object: nil, userInfo: ["zoneId": zoneId])
            return true
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.error()
            return false
        }
    }
}
