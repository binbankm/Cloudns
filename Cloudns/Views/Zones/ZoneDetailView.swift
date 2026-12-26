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

    var body: some View {
        let tier = planStore.tier(for: zone.id)
        List {
            if searchText.isEmpty {
                ZoneHeaderSection(zone: zone, planLabel: planLabel)
                if zone.status.lowercased() == "pending" {
                    activationCheckSection
                }
                featuresSection(tier: tier)
            } else {
                ZoneSettingsSections(zone: zone, searchText: searchText, tier: tier)
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Search settings"))
        .overlay {
            if !searchText.isEmpty && !ZoneSettingsSections.hasResults(for: searchText) {
                NativeSearchEmptyStateView(query: searchText)
            }
        }
        .navigationTitle(zone.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                favoriteButton
            }
        }
        .refreshable {
            await refreshZoneDetails()
            await planStore.refresh(zoneId: zone.id)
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
            FavoriteZonesManager.shared.toggle(zoneId: zone.id)
            isFavorite = FavoriteZonesManager.shared.isFavorite(zoneId: zone.id)
        } label: {
            Image(systemName: isFavorite ? AppSymbol.favoriteSelected : AppSymbol.favorite)
        }
        .accessibilityLabel(Text(isFavorite ? LocalizedStringKey("Remove from Favorites") : LocalizedStringKey("Add to Favorites")))
    }

    // MARK: - Overview (hidden while searching)

    private func featuresSection(tier: PlanTier) -> some View {
        Section {
            ForEach(ZoneFeatureGroup.allCases) { group in
                ZoneFeatureGroupRow(zone: zone, group: group, tier: tier)
            }
        } header: {
            Text("Features")
        }
    }

    /// Pending zones can ask Cloudflare to re-check the nameservers right away.
    private var activationCheckSection: some View {
        Section {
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
                withAnimation {
                    self.zone = updated
                }
                planStore.register(updated)
                RecentZonesManager.shared.recordVisit(zoneId: updated.id)
                WidgetDataStore.shared.syncZoneWithAnalytics(zone: updated)
            }
        } catch {
            // Keep the current zone snapshot when offline.
        }
    }
}
