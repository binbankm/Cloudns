import SwiftUI

// MARK: - DashboardRecentZonesSection

/// The last three domains opened (filled up with the first domains of the list), each with a
/// 24 h sparkline. Header has "+" (add domain) and "See All". Loading, error and empty states
/// are one compact row each, like the rest of the dashboard.
struct DashboardRecentZonesSection: View {
    @ObservedObject var viewModel: DashboardViewModel
    let onAddDomain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.headerToContent) {
            SectionHeaderBar(title: "Recent Domains") {
                HStack(alignment: .center, spacing: DesignTokens.Spacing.lg) {
                    Button(action: onAddDomain) {
                        Image(systemName: AppSymbol.add)
                            .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                            .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add Domain")
                    NavigationLink {
                        ZonesListView(embeddedInNavigation: true)
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.xxs) {
                            // No count here: the domain total already shows in "Overview".
                            Text("See All")
                            Image(systemName: AppSymbol.disclosure)
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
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
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                .foregroundStyle(.tint)
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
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
                subtitle: Text("Add your first domain to get started."),
                systemImage: AppIcon.domains.symbol
            ) {
                Button("Add Domain", action: onAddDomain)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.tint)
                    .frame(minHeight: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
        }
    }
}

// MARK: - RecentZoneRow

/// Same row as the Domains list (plan, status badges, sparkline), plus the card chevron.
private struct RecentZoneRow: View {
    let zone: Zone
    let sparkline: ZoneSparklineCache?

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            ZoneRowView(zone: zone, sparkline: sparkline)
            RowChevron()
        }
        .frame(minHeight: DesignTokens.Layout.entryRowMinHeight)
        .contentShape(Rectangle())
    }
}
