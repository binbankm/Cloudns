import SwiftUI
import WidgetKit

// MARK: - StatusSmallWidgetView

public struct StatusSmallWidgetView: View {
    let snapshot: CFStatusWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: CFStatusWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetSmallHeader(icon: AppSymbol.cloud, name: "Cloudflare", dotColor: statusColor)

            Spacer(minLength: 0)

            Image(systemName: snapshot.isOperational ? AppSymbol.success : AppSymbol.warning)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(statusColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if snapshot.isOperational {
                        Text("All Systems Operational", bundle: .widgetResources)
                    } else {
                        Text(verbatim: snapshot.description)
                    }
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.75)

                Group {
                    if snapshot.activeIncidentsCount > 0 {
                        Text("\(snapshot.activeIncidentsCount) Active Incident(s)", bundle: .widgetResources)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WidgetStatusColor.error.color)
                    } else {
                        WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .status)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetContentPadding(14)
        .widgetTextSizeLimit()
        .widgetURL(URL(string: "cloudns://tools/status"))
    }

    private var statusColor: Color {
        CFStatusColor.color(for: snapshot.indicator)
    }
}

/// Statuspage indicator → status colour, shared by the status widgets. Minor and major are
/// both warnings; only a critical incident is an error.
enum CFStatusColor {
    static func color(for indicator: String) -> Color {
        switch indicator.lowercased() {
        case "minor", "major": return WidgetStatusColor.warning.color
        case "critical": return WidgetStatusColor.error.color
        default: return WidgetStatusColor.success.color
        }
    }
}
