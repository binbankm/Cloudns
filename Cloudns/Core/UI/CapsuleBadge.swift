import SwiftUI

// MARK: - Capsule badge

/// The one badge style in the app: small text (optionally with a glyph) on a tinted capsule.
///
/// Every status chip, plan label, count and tag goes through `capsuleBadge(_:)`, so size, padding and
/// colors are the same on every page. The color meaning comes from `BadgeTone`: the theme accent for
/// decoration, a fixed `StatusTone` for status, or neutral gray.
private struct CapsuleBadgeModifier: ViewModifier {
    let tone: BadgeTone

    func body(content: Content) -> some View {
        content
            .font(DesignTokens.Typography.badgeFont)
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .padding(.horizontal, DesignTokens.Layout.badgeHorizontalPadding)
            .padding(.vertical, DesignTokens.Layout.badgeVerticalPadding)
            .badgeColors(tone)
            .clipShape(Capsule())
            // A badge never truncates ("托…" / "CNA…"): it keeps its ideal
            // width and the neighbouring title shrinks or wraps instead.
            .fixedSize(horizontal: true, vertical: false)
    }
}

extension View {
    /// Draws this text or label as a standard capsule badge in the given tone.
    func capsuleBadge(_ tone: BadgeTone) -> some View {
        modifier(CapsuleBadgeModifier(tone: tone))
    }

    /// Capsule badge in a category color (DNS record type, HTTP method, column type):
    /// same metrics as `capsuleBadge(_:)`, with the text darkened/lightened for contrast.
    func categoryBadge(color: Color) -> some View {
        font(DesignTokens.Typography.badgeFont)
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .padding(.horizontal, DesignTokens.Layout.badgeHorizontalPadding)
            .padding(.vertical, DesignTokens.Layout.badgeVerticalPadding)
            .foregroundStyle(color.readableBadgeText)
            .background(color.opacity(ColorContrast.badgeFillOpacity))
            .clipShape(Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// A capsule badge with an optional leading glyph. Status badges show the tone's own glyph, so the
/// state never depends on color alone.
struct CapsuleBadge: View {
    let text: Text
    let tone: BadgeTone
    var systemImage: String?

    init(_ title: LocalizedStringKey, tone: BadgeTone, systemImage: String? = nil) {
        self.text = Text(title)
        self.tone = tone
        self.systemImage = systemImage
    }

    init(verbatim title: String, tone: BadgeTone, systemImage: String? = nil) {
        self.text = Text(verbatim: title)
        self.tone = tone
        self.systemImage = systemImage
    }

    init(text: Text, tone: BadgeTone, systemImage: String? = nil) {
        self.text = text
        self.tone = tone
        self.systemImage = systemImage
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            text
        }
        .capsuleBadge(tone)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}

extension BadgeTone {
    /// The glyph a status badge shows next to its text; decorative and neutral badges have none.
    var statusSymbol: String? {
        if case .status(let status) = self { return status.symbol }
        return nil
    }
}

// MARK: - Solid status capsule & page indicator

/// A floating status banner as a solid capsule (offline mode): white text on the tone's dark
/// shade, which keeps ≥ 4.5:1 in both appearances where the plain system color would not.
struct SolidStatusCapsule: View {
    let title: LocalizedStringKey
    let tone: StatusTone
    let systemImage: String

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: systemImage)
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                .accessibilityHidden(true)
            Text(title)
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, DesignTokens.Spacing.xl)
        .padding(.vertical, DesignTokens.Spacing.md)
        .background(Capsule().fill(tone.solidFill))
        .overlay(Capsule().strokeBorder(Color.white.opacity(DesignTokens.Opacity.muted), lineWidth: DesignTokens.Stroke.hairline))
        .shadow(color: Color.black.opacity(DesignTokens.Opacity.subtle), radius: DesignTokens.Shadow.cardRadius, x: 0, y: DesignTokens.Shadow.yOffsetRaised)
        .accessibilityElement(children: .combine)
    }
}

/// Onboarding page dots: the current page is a theme-colored capsule, the rest small gray dots.
struct PageIndicator: View {
    let count: Int
    let current: Int

    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            ForEach(0 ..< count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? themeAccent : Color.secondary.opacity(DesignTokens.Opacity.muted))
                    .frame(
                        width: index == current
                            ? DesignTokens.Layout.pageIndicatorCurrentWidth
                            : DesignTokens.Layout.pageIndicatorDot,
                        height: DesignTokens.Layout.pageIndicatorDot
                    )
            }
        }
        .animation(reduceMotion ? .none : DesignTokens.Motion.spring, value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Page \(current + 1) of \(count)"))
    }
}
