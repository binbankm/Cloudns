import SwiftUI

// MARK: - DashboardAttentionCard

/// "Needs Attention" on the dashboard, first after the summary. Once everything was checked and
/// nothing needs a look it shrinks to one "All Good" row; while loading it shows nothing.
struct DashboardAttentionCard: View {
    let items: [DashboardAttentionItem]
    /// The sources behind the list were checked (an empty list then really means "all good").
    let isChecked: Bool
    let zones: [Zone]
    let pagesProjects: [PagesProject]
    let accountId: String?

    /// Rows shown before "Show All".
    private let collapsedLimit = 4
    @State private var expanded = false

    var body: some View {
        if items.isEmpty {
            if isChecked {
                allGoodRow
            }
        } else {
            VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
                SectionHeaderBar(title: "Needs Attention") {
                    CapsuleBadge(
                        verbatim: "\(items.count)",
                        tone: .warning,
                        systemImage: StatusTone.warning.symbol
                    )
                    .accessibilityLabel(Text("\(items.count) items"))
                }

                VStack(spacing: 0) {
                    let visible = expanded ? items : Array(items.prefix(collapsedLimit))
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                        row(for: item)
                        if index < visible.count - 1 {
                            CardRowDivider()
                        }
                    }
                    if items.count > collapsedLimit {
                        CardRowDivider()
                        Button {
                            withAnimation { expanded.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                Text(expanded ? "Show Less" : "Show All")
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: AppSymbol.disclosure)
                                    .font(.caption2.weight(.semibold))
                                    .rotationEffect(.degrees(expanded ? -90 : 90))
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                    }
                }
                .adaptiveCardSurface()
            }
            .onChange(of: items.count) { count in
                if count <= collapsedLimit { expanded = false }
            }
        }
    }

    private var allGoodRow: some View {
        DashboardStatusRow(
            title: Text("All Good"),
            subtitle: Text("Nothing needs attention right now"),
            systemImage: AppSymbol.success,
            tone: .success
        )
    }

    /// Every row opens something: when the exact target is no longer in the loaded lists
    /// (deleted or renamed since), the row falls back to the matching list page instead of
    /// showing a chevron that goes nowhere.
    @ViewBuilder
    private func row(for item: DashboardAttentionItem) -> some View {
        let content = AttentionRowContent(item: item)
        switch item.kind {
        case .cloudflareIncident:
            NavigationLink(destination: CloudflareStatusView()) { content }
                .buttonStyle(.plain)
        case .failedDeployment:
            if let accountId, let project = pagesProjects.first(where: { $0.name == item.targetId }) {
                NavigationLink(destination: PagesProjectDetailView(accountId: accountId, project: project)) { content }
                    .buttonStyle(.plain)
            } else if let accountId {
                NavigationLink(destination: PagesProjectsListView(accountId: accountId)) { content }
                    .buttonStyle(.plain)
            } else {
                AttentionRowContent(item: item, showsChevron: false)
            }
        case .certificateExpiring, .certificateProblem:
            NavigationLink(destination: EdgeCertificatesView(zoneId: item.targetId)) { content }
                .buttonStyle(.plain)
        case .pendingZone, .pausedZone, .developmentMode:
            if let zone = zones.first(where: { $0.id == item.targetId }) {
                NavigationLink(destination: ZoneDetailView(zone: zone)) { content }
                    .buttonStyle(.plain)
            } else {
                NavigationLink(destination: ZonesListView(embeddedInNavigation: true)) { content }
                    .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - AttentionRowContent

private struct AttentionRowContent: View {
    let item: DashboardAttentionItem
    var showsChevron = true

    var body: some View {
        HStack {
            IconListRow(
                title: Text(verbatim: item.title),
                subtitle: Text(reason),
                systemImage: symbol,
                tone: tone
            )
            if showsChevron {
                RowChevron()
            }
        }
        .padding(.horizontal, LayoutSpacing.cardPadding)
        .padding(.vertical, 8)
        .frame(minHeight: LayoutSpacing.minTapTarget)
        .contentShape(Rectangle())
    }

    private var symbol: String {
        switch item.kind {
        case .cloudflareIncident: return AppSymbol.cloudflareIncident
        case .certificateExpiring: return AppSymbol.certificateExpiring
        case .certificateProblem: return AppSymbol.certificateProblem
        case .failedDeployment: return AppSymbol.error
        case .pendingZone: return AppSymbol.pending
        case .pausedZone: return AppSymbol.paused
        case .developmentMode: return AppSymbol.developmentMode
        }
    }

    private var tone: StatusTone {
        switch item.kind {
        case .cloudflareIncident, .certificateProblem, .failedDeployment: return .error
        case .certificateExpiring, .pendingZone, .developmentMode: return .warning
        case .pausedZone: return .inactive
        }
    }

    private var reason: LocalizedStringKey {
        switch item.kind {
        case .cloudflareIncident: return "Cloudflare incident in progress"
        case .certificateExpiring: return "Certificate expires within 14 days"
        case .certificateProblem: return "Certificate expired or failed to issue"
        case .failedDeployment: return "Latest Pages deployment failed"
        case .pendingZone: return "Waiting for nameserver change"
        case .pausedZone: return "Cloudflare is paused"
        case .developmentMode: return "Development Mode is on (cache bypassed)"
        }
    }
}
