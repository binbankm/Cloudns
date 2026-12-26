import SwiftUI

// MARK: - Capsule badge

/// The one badge style in the app: small text (optionally with a glyph) on a tinted capsule.
///
/// Every status chip, plan label, count and tag goes through `capsuleBadge(_:)`, so size, padding and
/// colors are the same on every page. The color meaning comes from `BadgeTone`: the theme accent for
/// decoration, a fixed `StatusTone` for status, or neutral gray.
enum BadgeMetrics {
    static let font: Font = .caption2.weight(.medium)
    static let horizontalPadding: CGFloat = 6
    static let verticalPadding: CGFloat = 2
    static let iconSpacing: CGFloat = 3
}

private struct CapsuleBadgeModifier: ViewModifier {
    let tone: BadgeTone

    func body(content: Content) -> some View {
        content
            .font(BadgeMetrics.font)
            .lineLimit(1)
            .padding(.horizontal, BadgeMetrics.horizontalPadding)
            .padding(.vertical, BadgeMetrics.verticalPadding)
            .badgeColors(tone)
            .clipShape(Capsule())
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
        font(BadgeMetrics.font)
            .lineLimit(1)
            .padding(.horizontal, BadgeMetrics.horizontalPadding)
            .padding(.vertical, BadgeMetrics.verticalPadding)
            .foregroundStyle(color.readableBadgeText)
            .background(color.opacity(ColorContrast.badgeFillOpacity))
            .clipShape(Capsule())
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
        HStack(spacing: BadgeMetrics.iconSpacing) {
            if let systemImage {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            text
        }
        .capsuleBadge(tone)
        .fixedSize()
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
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Capsule().fill(tone.solidFill))
        .shadow(color: Color.black.opacity(0.15), radius: 8, x: 0, y: 3)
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
        HStack(spacing: 8) {
            ForEach(0 ..< count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? themeAccent : Color.secondary.opacity(0.25))
                    .frame(width: index == current ? 24 : 7, height: 7)
            }
        }
        .animation(reduceMotion ? .none : .spring(response: 0.35, dampingFraction: 0.7), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Page \(current + 1) of \(count)"))
    }
}
