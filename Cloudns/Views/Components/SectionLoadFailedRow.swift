import SwiftUI

/// Shown in place of a section's content when only that part of a page failed to load.
struct SectionLoadFailedRow: View {
    var message: LocalizedStringKey = "Couldn't load this section. Pull to refresh."

    var body: some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: StatusTone.warning.symbol)
        }
        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
        .foregroundStyle(StatusTone.warning.textColor)
        .lineSpacing(DesignTokens.Typography.lineSpacing)
        .padding(.vertical, DesignTokens.Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}
