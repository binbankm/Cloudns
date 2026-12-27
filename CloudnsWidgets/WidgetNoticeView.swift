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
                .font(DesignTokens.Typography.title3)
                .accessibilityLabel(titleText)
                .accessoryWidgetBackground()
        case .accessoryRectangular, .accessoryInline:
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Label {
                    titleText
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessoryWidgetBackground()
        default:
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                Image(systemName: AppSymbol.warning)
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(WidgetStatusColor.warning.color)
                    .accessibilityHidden(true)
                titleText
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                // The explanation may shrink further than the title: at the largest text sizes the
                // fourth line of a small widget would otherwise be cut off.
                Text(LocalizedStringKey(notice.detailKey), bundle: .widgetResources)
                    .font(DesignTokens.Typography.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(family == .systemSmall ? 5 : 3)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                Spacer(minLength: DesignTokens.Spacing.none)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetContentPadding(DesignTokens.Spacing.lg)
            .widgetBackground()
        }
    }

    private var titleText: Text {
        Text(LocalizedStringKey(notice.titleKey), bundle: .widgetResources)
    }
}
