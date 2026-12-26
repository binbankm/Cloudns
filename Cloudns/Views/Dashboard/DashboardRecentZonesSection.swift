import SwiftUI

// MARK: - DashboardRecentZonesSection

/// The last three domains opened (filled up with the first domains of the list), each with a
/// 24 h sparkline. Header has "+" (add domain) and "See All". Loading, error and empty states
/// are one compact row each, like the rest of the dashboard.
struct DashboardRecentZonesSection: View {
    @ObservedObject var viewModel: DashboardViewModel
    let onAddDomain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
            SectionHeaderBar(title: "Recent Domains") {
                HStack(alignment: .center, spacing: 12) {
                    Button(action: onAddDomain) {
                        Image(systemName: AppSymbol.add)
                            .font(.footnote.weight(.semibold))
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add Domain")
                    NavigationLink {
                        ZonesListView(embeddedInNavigation: true)
                    } label: {
                        HStack(spacing: 2) {
                            if viewModel.loadedCards.contains(.zones) {
                                Text("See All (\(viewModel.zones.count))")
                            } else {
                                Text("See All")
                            }
                            Image(systemName: AppSymbol.disclosure)
                                .font(.caption2.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                    }
                }
                .foregroundStyle(.tint)
            }
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.recentZones.isEmpty {
            CardRows(items: viewModel.recentZones) { zone in
                NavigationLink {
                    ZoneDetailView(zone: zone)
                } label: {
                    RecentZoneRow(zone: zone, sparkline: viewModel.sparklines[zone.id])
                }
                .buttonStyle(.plain)
            }
        } else if let zonesError = viewModel.cardErrors[.zones], !viewModel.loadedCards.contains(.zones) {
            DashboardStatusRow(
                title: Text("Couldn't Load Domains"),
                subtitle: Text(verbatim: zonesError),
                systemImage: AppSymbol.warning,
                tone: .warning
            ) {
                Button("Try Again") {
                    Task { await viewModel.retry(.zones) }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.tint)
            }
        } else if !viewModel.loadedCards.contains(.zones) {
            DashboardStatusRow(
                title: Text("Loading Domains…"),
                systemImage: AppIcon.domains.symbol
            ) {
                ProgressView()
            }
        } else {
            DashboardStatusRow(
                title: Text("No Domains Added"),
                subtitle: Text("Add your first domain to start managing DNS records and edge security."),
                systemImage: AppIcon.domains.symbol
            ) {
                Button("Add Domain", action: onAddDomain)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
            }
        }
    }
}

// MARK: - RecentZoneRow

private struct RecentZoneRow: View {
    let zone: Zone
    let sparkline: ZoneSparklineCache?

    var body: some View {
        HStack(spacing: 8) {
            // Same row as the Domains list: theme-colored domain glyph, plan underneath, and a
            // status capsule beside the name when the zone is not simply active.
            IconListRow(
                title: Text(verbatim: zone.name),
                subtitle: Text(verbatim: zone.plan?.displayName ?? PlanTier.unknown.displayName),
                systemImage: AppIcon.domains.symbol
            ) {
                if zone.paused {
                    Text("Paused")
                        .capsuleBadge(.status(.inactive))
                } else if zone.status.lowercased() == "pending" {
                    Text("Pending")
                        .capsuleBadge(.warning)
                }
                if (zone.developmentMode ?? 0) > 0 {
                    Text("Dev Mode")
                        .capsuleBadge(.warning)
                }
            }
            ZoneRowSparklineView(zoneId: zone.id, cached: sparkline)
            RowChevron()
        }
        .frame(minHeight: LayoutSpacing.minTapTarget)
        .contentShape(Rectangle())
    }
}
