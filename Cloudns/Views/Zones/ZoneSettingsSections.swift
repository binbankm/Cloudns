import SwiftUI

// MARK: - ZoneSettingsSections

/// Search results on the zone page: every settings page whose title or subtitle matches, grouped
/// under its section. Shown instead of the overview while the search field has text.
struct ZoneSettingsSections: View {
    let zone: Zone
    let searchText: String
    let tier: PlanTier

    var body: some View {
        ForEach(ZoneFeatureGroup.allCases) { group in
            let matches = group.features.filter { $0.matches(searchText) }
            if !matches.isEmpty {
                Section(header: Text(group.title)) {
                    ForEach(matches) { feature in
                        ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                    }
                }
            }
        }
    }

    /// Whether any page matches `query` (the zone page shows an empty state otherwise).
    static func hasResults(for query: String) -> Bool {
        ZoneFeature.allCases.contains { $0.matches(query) }
    }
}

// MARK: - ZoneFeatureRow

/// Row that opens one settings page. Pages the plan doesn't include keep their plan badge.
struct ZoneFeatureRow: View {
    let zone: Zone
    let feature: ZoneFeature
    let tier: PlanTier

    var body: some View {
        ZoneNavRowView(
            title: feature.title,
            subtitle: feature.subtitle,
            icon: feature.icon,
            planBadge: feature.planFeature.map { PlanBadge(feature: $0, zoneId: zone.id) },
            destination: feature.destination(zone: zone)
        )
        .opacity(feature.isNotIncluded(in: tier) ? 0.6 : 1)
    }
}

// MARK: - ZoneNavRowView

/// Settings row on the zone pages, drawn with the shared `IconListRow`.
struct ZoneNavRowView<Destination: View>: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let icon: String
    var badgeText: LocalizedStringKey?
    var planBadge: PlanBadge?
    let destination: Destination

    var body: some View {
        NavigationLink(destination: destination) {
            IconListRow(title: Text(title), subtitle: Text(subtitle), systemImage: icon) {
                if let badgeText {
                    Text(badgeText)
                        .capsuleBadge(.warning)
                }
                if let planBadge {
                    planBadge
                }
            }
        }
        // Stable, language-independent handle for UI tests.
        .accessibilityIdentifier("zone-nav-\(icon)")
    }
}
