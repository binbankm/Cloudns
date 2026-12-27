import SwiftUI
import WidgetKit

// MARK: - ZoneMediumWidgetView

public struct ZoneMediumWidgetView: View {
    let snapshot: ZoneWidgetSnapshot
    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: ZoneWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.lg) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                WidgetMediumHeader(
                    icon: AppSymbol.globeAmericas,
                    name: snapshot.name,
                    subtitle: snapshot.plan.map { Text(LocalizedStringKey($0), bundle: .widgetResources) }
                )
                Spacer(minLength: DesignTokens.Spacing.none)
                WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .zone)
                WidgetStatusLine(
                    status: Text(LocalizedStringKey(snapshot.status.capitalized), bundle: .widgetResources),
                    dotColor: snapshot.status == "active" ? WidgetStatusColor.success.fillColor : WidgetStatusColor.warning.fillColor,
                    badge: snapshot.isProxied ? WidgetBadge(title: Text("Proxied", bundle: .widgetResources), icon: AppSymbol.cloud) : nil
                )
            }
            .frame(width: WidgetMediumLayout.identityWidth, alignment: .leading)

            Divider()

            VStack(spacing: DesignTokens.Spacing.none) {
                WidgetMetricRow(title: "24h Requests", value: snapshot.formattedRequests, icon: AppSymbol.trend)
                WidgetMetricRow(title: "24h Bandwidth", value: snapshot.formattedBytes, icon: AppSymbol.upDown)
                WidgetMetricRow(title: "Cached", value: snapshot.formattedCachedRatio, icon: AppSymbol.workers)
                WidgetMetricRow(title: "Threats", value: snapshot.formattedThreats, icon: AppSymbol.managedRuleset)
            }
            .frame(maxWidth: .infinity)
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.zone(snapshot.id))
    }
}
