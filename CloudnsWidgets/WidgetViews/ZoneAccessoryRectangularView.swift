import SwiftUI
import WidgetKit

// MARK: - ZoneAccessoryRectangularView

/// Lock Screen rectangle: domain, 24 h requests, cache ratio, threats and how old the data is.
public struct ZoneAccessoryRectangularView: View {
    @Environment(\.locale) private var locale
    let snapshot: ZoneWidgetSnapshot
    /// The timeline entry's date, used for the data age.
    let referenceDate: Date

    public init(snapshot: ZoneWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: AppSymbol.domain)
                    .font(.caption2.weight(.bold))
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(verbatim: snapshot.name)
                    .font(.system(.footnote, design: .rounded).weight(.bold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if snapshot.isProxied {
                    Image(systemName: AppSymbol.cloud)
                        .font(.caption2)
                        .widgetAccentable()
                        .accessibilityLabel(Text("Proxied", bundle: .widgetResources))
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: snapshot.formattedRequests)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                Text("Requests", bundle: .widgetResources)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            // Icons carry the meaning here, so the numbers never have to share the line with words.
            HStack(spacing: 8) {
                Label {
                    Text(verbatim: snapshot.formattedCachedRatio)
                } icon: {
                    Image(systemName: AppSymbol.workers)
                        .widgetAccentable()
                }
                .accessibilityLabel(Text("Cached", bundle: .widgetResources))
                if (snapshot.threats24h ?? 0) > 0 {
                    Label {
                        Text(verbatim: snapshot.formattedThreats)
                    } icon: {
                        // Same threats symbol as the Zone small/medium metric rows.
                        Image(systemName: AppSymbol.managedRuleset)
                            .widgetAccentable()
                    }
                    .accessibilityLabel(Text("Threats", bundle: .widgetResources))
                }
                Spacer(minLength: 2)
                age
            }
            .labelStyle(CompactLabelStyle())
            .font(.system(.caption2, design: .rounded).weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.zone(snapshot.id))
    }

    /// Clock + "5m"; "—" before the app has synced this zone. No colour on the Lock Screen, so an
    /// old value is only told apart by its number.
    private var age: some View {
        Label {
            if WidgetFreshness.hasData(snapshot.lastUpdated) {
                Text(verbatim: WidgetFreshness.compactAge(snapshot.lastUpdated, now: referenceDate, locale: locale))
            } else {
                Text(verbatim: "—")
            }
        } icon: {
            Image(systemName: AppSymbol.clock)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            WidgetFreshness.hasData(snapshot.lastUpdated)
                ? WidgetFreshness.text(snapshot.lastUpdated, now: referenceDate, locale: locale)
                : Text(WidgetDataKind.zone.emptyHint, bundle: .widgetResources)
        )
    }
}

/// Icon and title with a 2 pt gap (the system label style is too wide for the Lock Screen).
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}
