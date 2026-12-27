import SwiftUI
import WidgetKit

// MARK: - Attention kind

/// The dashboard's attention kinds (`DashboardAttentionItem.Kind` raw values) with their symbol,
/// fixed status colour and reason. A kind added by a newer app shows as a generic warning.
enum AttentionKind: String {
    case cloudflareIncident
    case pendingZone
    case pausedZone
    case developmentMode
    case failedDeployment
    case certificateExpiring
    case certificateProblem

    var symbol: String {
        switch self {
        case .cloudflareIncident: return AppSymbol.cloudflareIncident
        case .certificateExpiring: return AppSymbol.certificateExpiring
        case .certificateProblem: return AppSymbol.certificateProblem
        case .failedDeployment: return AppSymbol.error
        case .pendingZone: return AppSymbol.pending
        case .pausedZone: return AppSymbol.paused
        case .developmentMode: return AppSymbol.developmentMode
        }
    }

    /// Status colours, the same as the dashboard card; they never follow the theme.
    var color: Color {
        switch self {
        case .cloudflareIncident, .certificateProblem, .failedDeployment:
            return WidgetStatusColor.error.color
        case .certificateExpiring, .pendingZone, .developmentMode:
            return WidgetStatusColor.warning.color
        case .pausedZone:
            return WidgetStatusColor.inactive.color
        }
    }

    var reason: LocalizedStringKey {
        switch self {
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

// MARK: - Attention widget view

/// The count and the most urgent items with their reason (one on small, three on medium).
struct AttentionWidgetView: View {
    let snapshot: AttentionWidgetSnapshot
    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date
    /// Items listed before "+N more".
    let visibleCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            header
            if snapshot.items.isEmpty {
                allClear
            } else {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
                    ForEach(snapshot.items.prefix(visibleCount)) { item in
                        AttentionRow(item: item)
                    }
                    if snapshot.totalCount > visibleCount {
                        Text("+\(snapshot.totalCount - visibleCount) more", bundle: .widgetResources)
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
            }
            WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .attention)
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
    }

    private var header: some View {
        // The shared small header; the warning glyph keeps its status colour while items exist
        // and falls back to the theme colour once everything is clear.
        WidgetSmallHeader(
            icon: AppSymbol.warning,
            name: String(localized: "Needs Attention", bundle: .widgetResources),
            iconColor: snapshot.items.isEmpty ? nil : WidgetStatusColor.warning.color,
            trailingText: snapshot.totalCount > 0 ? "\(snapshot.totalCount)" : nil
        )
    }

    private var allClear: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
            Image(systemName: AppSymbol.success)
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(WidgetStatusColor.success.color)
                .accessibilityHidden(true)
            Text("Nothing needs attention", bundle: .widgetResources)
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                .lineLimit(2)
                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Row

/// One flagged item: status symbol, name, and why it needs a look.
private struct AttentionRow: View {
    let item: AttentionWidgetSnapshot.Item

    private var kind: AttentionKind? { AttentionKind(rawValue: item.kind) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
            Image(systemName: kind?.symbol ?? AppSymbol.warning)
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(kind?.color ?? WidgetStatusColor.warning.color)
                .frame(width: DesignTokens.Icon.inline)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(verbatim: item.title)
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let kind {
                    Text(kind.reason, bundle: .widgetResources)
                        .font(DesignTokens.Typography.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
