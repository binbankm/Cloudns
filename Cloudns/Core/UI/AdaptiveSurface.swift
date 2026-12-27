import SwiftUI

// MARK: - Card surface

extension View {
    /// Standard card background for custom content cards.
    ///
    /// Deliberately not Liquid Glass: Apple's HIG (Materials) reserves Liquid Glass for the functional
    /// layer — tab bars, toolbars, sidebars, sheets — and says not to use it in the content layer.
    /// System bars pick up Liquid Glass automatically on iOS 26.
    func adaptiveCardSurface(cornerRadius: CGFloat = DesignTokens.Radius.card) -> some View {
        modifier(AdaptiveCardSurfaceModifier(cornerRadius: cornerRadius))
    }
}

/// Card fill plus a hairline edge and a soft shadow, so cards lift gently off the grouped
/// background in light mode and keep a defined edge in dark mode (where shadows vanish).
/// Both decorations are neutral grays; color meaning stays with the content.
private struct AdaptiveCardSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(shape.fill(DesignTokens.Colors.card))
            .overlay(
                shape.strokeBorder(
                    Color.primary.opacity(
                        colorScheme == .dark
                            ? DesignTokens.Opacity.hairlineDark
                            : DesignTokens.Opacity.hairlineLight
                    ),
                    lineWidth: DesignTokens.Stroke.hairline
                )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? DesignTokens.Opacity.shadowDark : DesignTokens.Opacity.shadowLight),
                radius: DesignTokens.Shadow.cardRadius, x: 0, y: DesignTokens.Shadow.yOffset
            )
    }
}

public extension View {
    /// Pins the navigation bar to the grouped-list background, always visible.
    ///
    /// Large-title and search pages change the bar's height as they push, pop
    /// and collapse; if the bar paints the default near-white material, its
    /// bottom edge is a seam that sweeps over the list during that animation.
    /// Painting it the same colour as the page (and keeping it visible at the
    /// scroll edge) removes the seam and the divider entirely. The global
    /// `UINavigationBarAppearance` in `CloudnsApp` says the same thing for
    /// pages that do not apply this; both layers agree so neither can
    /// reintroduce the band.
    @ViewBuilder
    func stableNavigationBarBackground() -> some View {
        if #available(iOS 26.0, *) {
            // iOS 26 draws the bar as Liquid Glass and owns the large-title
            // layout; forcing an opaque SwiftUI toolbar background on top of
            // the opaque UIKit appearance left the large-title area reserved
            // but the title itself unrendered on all five tab roots, and the
            // floating tab bar still showed content through it. Let the
            // system bar render on iOS 26; the opaque pin stays for iOS
            // 16-25, where it removes the seam described above.
            self
        } else {
            toolbarBackground(DesignTokens.Colors.page, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    /// Bottom room for scrollable pages that are not `UnifiedCardPage`
    /// (plain lists, tables): the last row clears the floating tab bar
    /// instead of ending underneath it.
    func tabBarBottomClearance() -> some View {
        safeAreaInset(edge: .bottom, spacing: DesignTokens.Spacing.none) {
            Color.clear.frame(height: DesignTokens.Spacing.tabBarClearance)
        }
    }
}
