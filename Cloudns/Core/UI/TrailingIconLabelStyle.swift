import SwiftUI

/// Title first, icon after it, as on "Continue →" buttons.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            configuration.title
            configuration.icon
        }
    }
}
