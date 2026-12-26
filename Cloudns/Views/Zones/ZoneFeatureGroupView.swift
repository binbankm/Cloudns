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
        List {
            Section {
                ForEach(group.includedFeatures(tier: tier)) { feature in
                    ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                }
            } footer: {
                if !tier.isKnown && group.features.contains(where: { $0.planFeature != nil }) {
                    FeatureFooter(text: "Plan unknown: features that need a paid plan are listed but not folded.")
                }
            }

            let notIncluded = group.notIncludedFeatures(tier: tier)
            if !notIncluded.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsNotIncluded) {
                        ForEach(notIncluded) { feature in
                            ZoneFeatureRow(zone: zone, feature: feature, tier: tier)
                        }
                    } label: {
                        Text("Not Included in \(tier.displayName)")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    FeatureFooter(text: "These pages need a higher plan or a paid add-on. You can still open them to see what they offer.")
                }
            }
        }
        .listStyle(.insetGrouped)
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
                IconListRow(title: Text(group.title), subtitle: pageList, systemImage: group.icon)
            }
            .accessibilityIdentifier("zone-group-\(group.rawValue)")
        }
    }

    private var pageList: Text {
        let titles = group.features.map { Text($0.title) }
        guard let first = titles.first else { return Text(verbatim: "") }
        return titles.dropFirst().reduce(first) { result, next in result + Text(verbatim: " · ") + next }
    }
}
