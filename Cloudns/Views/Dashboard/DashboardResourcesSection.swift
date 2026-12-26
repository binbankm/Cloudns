import SwiftUI

// MARK: - DashboardResourcesSection

/// "Overview": domains, Workers & Pages, storage and tunnels as one compact 2 × 2 card with
/// dividers (not four separate stat cards). Each cell follows the `StatTile` shape — icon and
/// label on top, value underneath, one-line caption last — so it reads the same as the summary
/// stats above it. A loaded cell opens its list; a failed cell shows the error and retries only
/// itself when tapped.
struct DashboardResourcesSection: View {
    @ObservedObject var viewModel: DashboardViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
            SectionHeaderBar("Overview")
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    cell(.zones)
                    Divider()
                    cell(.compute)
                }
                Divider()
                    .padding(.horizontal, LayoutSpacing.cardPadding)
                HStack(spacing: 0) {
                    cell(.storage)
                    Divider()
                    cell(.tunnels)
                }
            }
            .adaptiveCardSurface()
        }
    }

    @ViewBuilder
    private func cell(_ card: DashboardCard) -> some View {
        if viewModel.cardErrors[card] != nil {
            Button {
                HapticManager.selection()
                Task { await viewModel.retry(card) }
            } label: {
                cellContent(card)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.retryingCards.contains(card))
            .accessibilityHint("Couldn't load. Double-tap to retry.")
        } else {
            NavigationLink {
                destination(card)
            } label: {
                cellContent(card)
            }
            .buttonStyle(.plain)
            .hoverEffect(.lift)
        }
    }

    private func cellContent(_ card: DashboardCard) -> some View {
        let isRetrying = viewModel.retryingCards.contains(card)
        let error = isRetrying ? nil : viewModel.cardErrors[card]
        return VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
            HStack(spacing: 6) {
                ListRowIcon(icon: symbol(card), style: .inline)
                    .frame(height: IconSpec.inline.columnWidth)
                title(card)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if error != nil {
                    Image(systemName: AppSymbol.refresh)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(StatusTone.warning.textColor)
                        .accessibilityHidden(true)
                } else {
                    RowChevron()
                }
            }
            Text(verbatim: StatTile.displayValue(viewModel.loadedValue(card)))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(error == nil ? Color.primary : StatusTone.warning.textColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            caption(card, error: error, isRetrying: isRetrying)
                .font(.caption2)
                .foregroundStyle(error == nil ? Color.secondary : StatusTone.warning.textColor)
                .lineLimit(error == nil ? 1 : 2)
                .minimumScaleFactor(0.85)
        }
        .padding(LayoutSpacing.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func caption(_ card: DashboardCard, error: String?, isRetrying: Bool) -> Text {
        if let error {
            return Text(verbatim: error)
        }
        if viewModel.loadedValue(card) == nil || isRetrying {
            return Text("Loading…")
        }
        return detail(card)
    }

    private func title(_ card: DashboardCard) -> Text {
        switch card {
        case .zones: return Text("Domains")
        case .compute: return Text("Workers & Pages")
        case .storage: return Text("Storage & Databases")
        case .tunnels: return Text("Zero Trust Tunnels")
        }
    }

    private func symbol(_ card: DashboardCard) -> String {
        switch card {
        case .zones: return AppIcon.domains.symbol
        case .compute: return AppIcon.workers.symbol
        case .storage: return AppIcon.kvAndD1.symbol
        case .tunnels: return AppIcon.tunnels.symbol
        }
    }

    private func detail(_ card: DashboardCard) -> Text {
        switch card {
        case .zones: return Text("Active Domains")
        case .compute: return Text("\(viewModel.workers.count) Workers · \(viewModel.pages.count) Pages")
        case .storage: return Text("\(viewModel.kvCount) KV · \(viewModel.r2Count) R2 · \(viewModel.d1Count) D1")
        case .tunnels: return Text("\(viewModel.healthyTunnelsCount) Healthy")
        }
    }

    @ViewBuilder
    private func destination(_ card: DashboardCard) -> some View {
        switch card {
        case .zones:
            ZonesListView(embeddedInNavigation: true)
        case .compute, .storage:
            // Both live on the Platform hub (compute and storage sections); there is no
            // storage-only list page, and opening KV alone hid R2 and D1.
            DeveloperHubView(embeddedInNavigation: true)
        case .tunnels:
            if let accountId = viewModel.accountId {
                TunnelsListView(accountId: accountId)
            } else {
                accountUnavailable
            }
        }
    }

    /// Shown instead of an account-scoped page when no Cloudflare account ID is available yet.
    private var accountUnavailable: some View {
        NativeEmptyStateView(
            title: "Account Unavailable",
            systemImage: AppSymbol.accountUnknown,
            description: "Cloudns could not determine your Cloudflare account ID. Refresh the dashboard and try again.",
            actionTitle: "Try Again",
            action: {
                Task { await viewModel.fetchDashboard(isRefresh: true) }
            }
        )
        .navigationTitle("Zero Trust Tunnels")
        .navigationBarTitleDisplayMode(.inline)
    }
}
