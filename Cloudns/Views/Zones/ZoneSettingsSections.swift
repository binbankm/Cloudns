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
            // Plan-included pages first; not-included ones keep their badge at the end
            // instead of interleaving by catalog order.
            let matches = group.features.filter { $0.matches(searchText) }
                .sorted { !$0.isNotIncluded(in: tier) && $1.isNotIncluded(in: tier) }
            if !matches.isEmpty {
                UnifiedCardSection(title: Text(group.title)) {
                    UnifiedCardGroup {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, feature in
                            ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                            if index < matches.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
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

/// Row that opens one settings page, with its Free/Pro/Business/Enterprise tier badge.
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
        // No dimming: the plan badge already carries the tier, and 0.6 opacity
        // pushed the subtitle below readable contrast.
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
            HStack(spacing: DesignTokens.Spacing.md) {
                IconListRow(title: Text(title), subtitle: Text(subtitle), systemImage: icon) {
                    if let badgeText {
                        Text(badgeText)
                            .capsuleBadge(.warning)
                    }
                    if let planBadge {
                        planBadge
                    }
                }
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        // Stable, language-independent handle for UI tests.
        .accessibilityIdentifier("zone-nav-\(icon)")
    }
}
