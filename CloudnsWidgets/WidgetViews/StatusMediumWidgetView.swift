import SwiftUI
import WidgetKit

// MARK: - StatusMediumWidgetView

public struct StatusMediumWidgetView: View {
    let snapshot: CFStatusWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: CFStatusWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.md) {
                WidgetMediumHeader(
                    icon: AppSymbol.cloud,
                    name: String(localized: "Cloudflare Global Status", bundle: .widgetResources),
                    subtitle: nil
                )
                Spacer(minLength: DesignTokens.Spacing.xs)
                WidgetBadge(
                    title: Text(
                        LocalizedStringKey(snapshot.isOperational ? "Operational" : snapshot.indicator.capitalized),
                        bundle: .widgetResources
                    ),
                    tint: statusColor
                )
            }

            Divider()

            HStack(alignment: .center, spacing: DesignTokens.Spacing.lg) {
                Image(systemName: snapshot.isOperational ? AppSymbol.dnssec : AppSymbol.warning)
                    .font(.system(size: DesignTokens.Icon.listRow, weight: DesignTokens.Weight.semibold))
                    .foregroundStyle(statusColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    Group {
                        if snapshot.isOperational {
                            Text("All Systems Operational", bundle: .widgetResources)
                        } else {
                            Text(verbatim: snapshot.description)
                        }
                    }
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)

                    Group {
                        if let incident = snapshot.latestIncidentTitle, !incident.isEmpty {
                            Text(verbatim: incident)
                                .lineLimit(2)
                        }
                    }
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)

                    WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .status)
                }

                Spacer(minLength: DesignTokens.Spacing.none)
            }
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
        .widgetURL(URL(string: "cloudns://tools/status"))
    }

    private var statusColor: Color {
        CFStatusColor.color(for: snapshot.indicator)
    }
}
