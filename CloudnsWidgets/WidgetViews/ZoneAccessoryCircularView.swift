import SwiftUI
import WidgetKit

// MARK: - ZoneAccessoryCircularView

public struct ZoneAccessoryCircularView: View {
    let snapshot: ZoneWidgetSnapshot

    public init(snapshot: ZoneWidgetSnapshot) {
        self.snapshot = snapshot
    }

    public var body: some View {
        // Unknown ratio: an empty ring with "—", not a made-up value.
        Gauge(value: min(1.0, max(0.0, snapshot.cachedRatio ?? 0))) {
            Image(systemName: AppSymbol.workers)
                .font(DesignTokens.Typography.caption2)
                .widgetAccentable()
        } currentValueLabel: {
            Text(verbatim: snapshot.formattedCachedRatio)
                .font(DesignTokens.Typography.caption2Rounded.weight(DesignTokens.Weight.bold))
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetURL(WidgetLink.zone(snapshot.id))
    }
}
