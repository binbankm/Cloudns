import SwiftUI
import WidgetKit

// MARK: - QuickActionsWidgetView

/// Four shortcuts into the app's tools. Plain icons in the theme colour, no coloured tiles (the app's
/// rule for entry icons); each opens a `cloudns://tools/…` deep link handled by `DeepLinkRouter`.
public struct QuickActionsWidgetView: View {
    @Environment(\.widgetAccent) private var accent

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetSmallHeader(
                icon: AppSymbol.hyperdrive,
                name: String(localized: "Cloudns Quick Deck", bundle: .widgetResources)
            )

            HStack(spacing: 6) {
                ForEach(QuickAction.allCases) { action in
                    if let destination = action.url {
                        Link(destination: destination) {
                            tile(action)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .widgetContentPadding(12)
        .widgetTextSizeLimit()
    }

    private func tile(_ action: QuickAction) -> some View {
        VStack(spacing: 6) {
            Image(systemName: action.icon)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(accent)
                .frame(height: 26)
                .accessibilityHidden(true)
            Text(action.title, bundle: .widgetResources)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Color.primary) // `.primary` would pick up the link tint
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

// MARK: - Actions

private enum QuickAction: String, CaseIterable, Identifiable {
    case dig
    case trace
    case status
    case ipranges

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .dig: return "DoH Dig"
        case .trace: return "Trace Route"
        case .status: return "CF Status"
        case .ipranges: return "IP Ranges"
        }
    }

    var icon: String {
        switch self {
        case .dig: return AppSymbol.search
        case .trace: return AppSymbol.curve
        case .status: return AppSymbol.cloud
        case .ipranges: return AppSymbol.network
        }
    }

    /// `cloudns://tools/<name>`; the names match `DeepLinkRouter`.
    var url: URL? {
        URL(string: "cloudns://tools/\(rawValue)")
    }
}
