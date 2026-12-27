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
        // No inter-row spacing: the Lock Screen rectangle's height is fixed and the rows' own
        // line heights already separate them.
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
            HStack(spacing: DesignTokens.Spacing.xs) {
                Image(systemName: AppSymbol.domain)
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.bold))
                    .widgetAccentable()
                    .accessibilityHidden(true)
                Text(verbatim: snapshot.name)
                    .font(DesignTokens.Typography.footnoteRounded.weight(DesignTokens.Weight.bold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: DesignTokens.Spacing.none)
                if snapshot.isProxied {
                    Image(systemName: AppSymbol.cloud)
                        .font(DesignTokens.Typography.caption2)
                        .widgetAccentable()
                        .accessibilityLabel(Text("Proxied", bundle: .widgetResources))
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.xs) {
                Text(verbatim: snapshot.formattedRequests)
                    .font(DesignTokens.Typography.title3Rounded.weight(DesignTokens.Weight.heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                Text("Requests", bundle: .widgetResources)
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            }

            // Icons carry the meaning here, so the numbers never have to share the line with words.
            HStack(spacing: DesignTokens.Spacing.md) {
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
                Spacer(minLength: DesignTokens.Spacing.xxs)
                age
            }
            .labelStyle(CompactLabelStyle())
            .font(DesignTokens.Typography.caption2Rounded.weight(DesignTokens.Weight.semibold))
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

/// Icon and title with the tightest token gap (the system label style is too wide for the Lock Screen).
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DesignTokens.Spacing.xxs) {
            configuration.icon
            configuration.title
        }
    }
}
