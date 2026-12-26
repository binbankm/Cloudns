import SwiftUI

// MARK: - Card surface

/// One set of metrics for every custom content card, so cards drawn outside `List` match each other.
public enum CardStyle {
    public static let cornerRadius: CGFloat = 16
    /// Smaller tiles placed inside a card.
    public static let innerCornerRadius: CGFloat = 10
    /// Text fields and code/expression boxes drawn outside a `List` row.
    public static let fieldCornerRadius: CGFloat = 12
    public static let padding: CGFloat = 16
}

public extension View {
    /// Standard card background for custom content cards.
    ///
    /// Deliberately not Liquid Glass: Apple's HIG (Materials) reserves Liquid Glass for the functional
    /// layer — tab bars, toolbars, sidebars, sheets — and says not to use it in the content layer.
    /// System bars pick up Liquid Glass automatically on iOS 26.
    func adaptiveCardSurface(cornerRadius: CGFloat = CardStyle.cornerRadius) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }
}

public extension View {
    /// Pulls the first section of an inset-grouped list up under a pinned search field.
    /// The default top margin left about 50 pt of empty space between the search field and the first card.
    @ViewBuilder
    func compactListTopMargin() -> some View {
        if #available(iOS 17.0, *) {
            contentMargins(.top, 8, for: .scrollContent)
        } else {
            self
        }
    }
}
