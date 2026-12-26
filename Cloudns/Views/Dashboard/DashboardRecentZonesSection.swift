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
                HStack(spacing: 16) {
                    Button(action: onAddDomain) {
                        Image(systemName: AppSymbol.add)
                            .frame(minWidth: 36, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add Domain")
                    NavigationLink {
                        ZonesListView(embeddedInNavigation: true)
                    } label: {
                        if viewModel.loadedCards.contains(.zones) {
                            Text("See All (\(viewModel.zones.count))")
                        } else {
                            Text("See All")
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
            statusRow(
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
            statusRow(
                title: Text("Recent Domains"),
                subtitle: Text("Loading…"),
                systemImage: AppIcon.domains.symbol
            ) {
                ProgressView()
            }
        } else {
            statusRow(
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

    private func statusRow<Trailing: View>(
        title: Text,
        subtitle: Text,
        systemImage: String,
        tone: StatusTone? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: LayoutSpacing.iconText) {
            IconListRow(title: title, subtitle: subtitle, systemImage: systemImage, tone: tone)
            trailing()
        }
        .padding(.horizontal, LayoutSpacing.cardPadding)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget, alignment: .leading)
        .adaptiveCardSurface()
    }
}

// MARK: - RecentZoneRow

private struct RecentZoneRow: View {
    let zone: Zone
    let sparkline: ZoneSparklineCache?

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            // Same letter avatar as the Domains list.
            AccountAvatarView(identifier: zone.name, size: IconSpec.listRow.columnWidth, showShadow: false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: zone.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                subtitle
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            ZoneRowSparklineView(zoneId: zone.id, cached: sparkline)
            RowChevron()
        }
        .frame(minHeight: LayoutSpacing.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Plan, plus the zone state when it is not simply active (the attention card explains it).
    private var subtitle: Text {
        let plan = Text(verbatim: zone.plan?.displayName ?? PlanTier.unknown.displayName)
        if zone.paused {
            return plan + Text(verbatim: " · ") + Text("Paused")
        }
        if zone.status.lowercased() == "pending" {
            return plan + Text(verbatim: " · ") + Text("Pending")
        }
        if (zone.developmentMode ?? 0) > 0 {
            return plan + Text(verbatim: " · ") + Text("Development Mode")
        }
        return plan
    }
}
