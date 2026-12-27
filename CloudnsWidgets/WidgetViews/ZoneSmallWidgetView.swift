import SwiftUI
import WidgetKit

// MARK: - ZoneSmallWidgetView

public struct ZoneSmallWidgetView: View {
    let snapshot: ZoneWidgetSnapshot
    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: ZoneWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            WidgetSmallHeader(
                icon: AppSymbol.domain,
                name: snapshot.name,
                dotColor: snapshot.status == "active" ? WidgetStatusColor.success.fillColor : WidgetStatusColor.warning.fillColor
            )
            WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .zone)

            VStack(spacing: DesignTokens.Spacing.none) {
                WidgetMetricRow(title: "Requests", value: snapshot.formattedRequests, icon: AppSymbol.trend)
                WidgetMetricRow(title: "Bandwidth", value: snapshot.formattedBytes, icon: AppSymbol.upDown)
                WidgetMetricRow(title: "Cached", value: snapshot.formattedCachedRatio, icon: AppSymbol.workers)
                WidgetMetricRow(title: "Threats", value: snapshot.formattedThreats, icon: AppSymbol.managedRuleset)
            }
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.zone(snapshot.id))
    }
}
