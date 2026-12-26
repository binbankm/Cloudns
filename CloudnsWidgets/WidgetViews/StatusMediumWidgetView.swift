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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                WidgetMediumHeader(
                    icon: AppSymbol.cloud,
                    name: String(localized: "Cloudflare Global Status", bundle: .widgetResources),
                    subtitle: nil
                )
                Spacer(minLength: 4)
                WidgetBadge(
                    title: Text(
                        LocalizedStringKey(snapshot.isOperational ? "Operational" : snapshot.indicator.capitalized),
                        bundle: .widgetResources
                    ),
                    tint: statusColor
                )
            }

            Divider()

            HStack(alignment: .center, spacing: 12) {
                Image(systemName: snapshot.isOperational ? AppSymbol.dnssec : AppSymbol.warning)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Group {
                        if snapshot.isOperational {
                            Text("All Systems Operational", bundle: .widgetResources)
                        } else {
                            Text(verbatim: snapshot.description)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)

                    Group {
                        if let incident = snapshot.latestIncidentTitle, !incident.isEmpty {
                            Text(verbatim: incident)
                                .lineLimit(2)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.8)

                    WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .status)
                }

                Spacer(minLength: 0)
            }
        }
        .widgetContentPadding(14)
        .widgetTextSizeLimit()
        .widgetURL(URL(string: "cloudns://tools/status"))
    }

    private var statusColor: Color {
        CFStatusColor.color(for: snapshot.indicator)
    }
}
