import SwiftUI

// MARK: - ZoneFeatureGroupView

/// One group of zone settings (DNS, Security, …). Pages Cloudflare documents as not part of the
/// zone's plan are folded into a collapsed section at the bottom; with an unknown plan nothing is
/// folded and the footer says so.
struct ZoneFeatureGroupView: View {
    let zone: Zone
    let group: ZoneFeatureGroup

    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showsNotIncluded = false

    var body: some View {
        let tier = planStore.tier(for: zone.id)
        UnifiedCardPage {
            let included = group.includedFeatures(tier: tier)
            if !included.isEmpty {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        ForEach(Array(included.enumerated()), id: \.element.id) { index, feature in
                            ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                            if index < included.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                } footer: {
                    if !tier.isKnown && group.features.contains(where: { $0.planFeature != nil }) {
                        FeatureFooter(text: "Plan unknown: features that need a paid plan are listed but not folded.")
                    }
                }
            }

            let notIncluded = group.notIncludedFeatures(tier: tier)
            if !notIncluded.isEmpty {
                UnifiedCardGroup {
                    Button {
                        withAnimation(DesignTokens.Motion.standard) { showsNotIncluded.toggle() }
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            Text("Not Included in \(tier.displayName)")
                                .font(DesignTokens.Typography.body)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: DesignTokens.Spacing.md)
                            Image(systemName: AppSymbol.disclosure)
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                                .subtleForeground()
                                .rotationEffect(.degrees(showsNotIncluded ? 90 : 0))
                                .animation(DesignTokens.Motion.standard, value: showsNotIncluded)
                                .accessibilityHidden(true)
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(Text(showsNotIncluded ? LocalizedStringKey("Expanded") : LocalizedStringKey("Collapsed")))
                    if showsNotIncluded {
                        ForEach(notIncluded) { feature in
                            UnifiedCardDivider()
                            ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                        }
                    }
                }
            }
        }
        .navigationTitle(group.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await planStore.ensureLoaded(zoneId: zone.id) }
    }
}

// MARK: - ZoneFeatureGroupRow

/// Entry on the zone page: opens the group, or the page itself when the group has one page.
/// The subtitle lists the group's pages, so the entry says what is inside without made-up numbers.
struct ZoneFeatureGroupRow: View {
    let zone: Zone
    let group: ZoneFeatureGroup
    let tier: PlanTier

    var body: some View {
        if let feature = group.singleFeature {
            ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
        } else {
            NavigationLink {
                ZoneFeatureGroupView(zone: zone, group: group)
            } label: {
                HStack(spacing: DesignTokens.Spacing.md) {
                    IconListRow(title: Text(group.title), subtitle: pageList, systemImage: group.icon, subtitleLineLimit: 2)
                    RowChevron()
                }
                .unifiedCardRow()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("zone-group-\(group.rawValue)")
        }
    }

    private var pageList: Text {
        // First three pages plus an explicit ellipsis when there are more, so the
        // subtitle never silently pretends the group ends at the third page.
        let titles = group.features.prefix(3).map { Text($0.title) }
        guard let first = titles.first else { return Text(verbatim: "") }
        let listed = titles.dropFirst().reduce(first) { result, next in result + Text(verbatim: " · ") + next }
        return group.features.count > 3 ? listed + Text(verbatim: " · …") : listed
    }
}
