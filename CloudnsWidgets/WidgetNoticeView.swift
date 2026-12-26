import SwiftUI
import WidgetKit

// MARK: - Widget notice

/// What a widget shows instead of numbers when it has nothing real to show (see `WidgetNotice`).
/// Tapping it opens the app, which is where every notice is resolved.
struct WidgetNoticeView: View {
    @Environment(\.widgetFamily) private var family
    let notice: WidgetNotice

    var body: some View {
        content
            .widgetTextSizeLimit()
            .widgetURL(WidgetLink.home)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: AppSymbol.warning)
                .font(.title3)
                .accessibilityLabel(titleText)
                .accessoryWidgetBackground()
        case .accessoryRectangular, .accessoryInline:
            VStack(alignment: .leading, spacing: 2) {
                Label {
                    titleText
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .font(.caption.weight(.semibold))
                .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessoryWidgetBackground()
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: AppSymbol.warning)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(WidgetStatusColor.warning.color)
                    .accessibilityHidden(true)
                titleText
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.75)
                // The explanation may shrink further than the title: at the largest text sizes the
                // fourth line of a small widget would otherwise be cut off.
                Text(LocalizedStringKey(notice.detailKey), bundle: .widgetResources)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(family == .systemSmall ? 5 : 3)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetContentPadding(12)
            .widgetBackground()
        }
    }

    private var titleText: Text {
        Text(LocalizedStringKey(notice.titleKey), bundle: .widgetResources)
    }
}
