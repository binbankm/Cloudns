import SwiftUI

// MARK: - ZoneDetailView

/// Zone page: header card (name, status/plan/setup chips, nameservers, quick actions), the
/// nameserver re-check for pending zones and nine feature groups. Typing in the search field
/// replaces the overview with every matching settings page.
struct ZoneDetailView: View {
    let initialZone: Zone
    @State private var zone: Zone
    @ObservedObject private var planStore = ZonePlanStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isCheckingActivation = false
    @State private var searchText = ""
    @State private var isFavorite = false

    init(zone: Zone) {
        self.initialZone = zone
        self._zone = State(initialValue: zone)
    }

    /// Whitespace alone is not a search: it must not replace the overview
    /// with the full settings index.
    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let tier = planStore.tier(for: zone.id)
        UnifiedCardPage(onRefresh: {
            await refreshZoneDetails()
            await planStore.refresh(zoneId: zone.id)
        }) {
            if !isSearching {
                ZoneHeaderSection(zone: zone, planLabel: planLabel)
                    // The quick-actions model seeds paused / development mode
                    // from the zone once; when a refresh (or the Advanced page)
                    // changes them, rebuild it instead of showing stale state.
                    .id("\(zone.id)-\(zone.paused)-\(zone.developmentMode ?? -1)")
                if zone.status.lowercased() == "pending" {
                    activationCheckSection
                }
                featuresSection(tier: tier)
            } else {
                ZoneSettingsSections(zone: zone, searchText: searchText, tier: tier)
            }
        }
        .keyboardDismissible()
        .expandableSearch(text: $searchText, prompt: Text("Search settings"))
        .overlay {
            if isSearching && !ZoneSettingsSections.hasResults(for: searchText) {
                NativeSearchEmptyStateView(query: searchText)
            }
        }
        .navigationTitle("Domain")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                favoriteButton
            }
        }
        .task {
            planStore.register(zone)
            await refreshZoneDetails()
            await planStore.ensureLoaded(zoneId: zone.id)
        }
        .onReceive(NotificationCenter.default.publisher(for: .zoneUpdated)) { _ in
            Task { await refreshZoneDetails() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zoneDeleted)) { notif in
            if let deletedId = notif.userInfo?["zoneId"] as? String {
                if deletedId == zone.id {
                    dismiss()
                }
            } else {
                dismiss()
            }
        }
        .onAppear {
            RecentZonesManager.shared.recordVisit(zoneId: zone.id)
            WidgetDataStore.shared.syncZoneWithAnalytics(zone: zone)
            isFavorite = FavoriteZonesManager.shared.isFavorite(zoneId: zone.id)
        }
    }

    /// Favourite domains come first in the zone widget's domain picker.
    private var favoriteButton: some View {
        Button {
            HapticManager.selection()
            FavoriteZonesManager.shared.toggle(zoneId: zone.id)
            isFavorite = FavoriteZonesManager.shared.isFavorite(zoneId: zone.id)
        } label: {
            Image(systemName: isFavorite ? AppSymbol.favoriteSelected : AppSymbol.favorite)
        }
        .accessibilityLabel(Text(isFavorite ? LocalizedStringKey("Remove from Favorites") : LocalizedStringKey("Add to Favorites")))
    }

    // MARK: - Overview (hidden while searching)

    private func featuresSection(tier: PlanTier) -> some View {
        UnifiedCardSection(title: "Features") {
            UnifiedCardGroup {
                ForEach(Array(ZoneFeatureGroup.allCases.enumerated()), id: \.element.id) { index, group in
                    ZoneFeatureGroupRow(zone: zone, group: group, tier: tier)
                    if index < ZoneFeatureGroup.allCases.count - 1 {
                        UnifiedCardDivider()
                    }
                }
            }
        }
    }

    /// Pending zones can ask Cloudflare to re-check the nameservers right away.
    private var activationCheckSection: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                FeatureButtonRow(
                    title: "Re-check Nameservers", icon: AppSymbol.sync,
                    trailing: {
                        if isCheckingActivation {
                            ProgressView()
                        }
                    }
                ) {
                    Task { await rerunActivationCheck() }
                }
                .disabled(isCheckingActivation)
            }
        } footer: {
            FeatureFooter(text: "Cloudflare allows a new check every 5 minutes on paid plans and once an hour on the Free plan.")
        }
    }

    private func rerunActivationCheck() async {
        isCheckingActivation = true
        defer { isCheckingActivation = false }
        do {
            try await ZoneService.shared.rerunActivationCheck(zoneId: zone.id)
            HapticManager.notification(.success)
            ToastManager.shared.showSuccess("Activation check requested")
            await refreshZoneDetails()
        } catch {
            HapticManager.notification(.error)
            ToastManager.shared.showError(raw: APIError.formatCloudflareError(error.localizedDescription))
        }
    }

    /// Subscription-based plan when known, otherwise the legacy zone plan, otherwise "Unknown Plan".
    private var planLabel: String {
        let tier = planStore.tier(for: zone.id)
        if tier.isKnown { return tier.displayName }
        return zone.plan?.displayName ?? PlanTier.unknown.displayName
    }

    private func refreshZoneDetails() async {
        do {
            let updated = try await ZoneService.shared.getZoneDetails(zoneId: initialZone.id)
            await MainActor.run {
                // No animation: this refresh also lands while returning from a
                // pushed page, and animating the header height there made the
                // list visibly jump under the pop transition.
                self.zone = updated
                planStore.register(updated)
                RecentZonesManager.shared.recordVisit(zoneId: updated.id)
                WidgetDataStore.shared.syncZoneWithAnalytics(zone: updated)
            }
        } catch {
            // Keep the current zone snapshot when offline.
        }
    }
}
