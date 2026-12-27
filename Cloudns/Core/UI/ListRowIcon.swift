import SwiftUI
import UIKit

// MARK: - ListRowIcon

/// The one entry-icon style in the app: no tile, a monochrome outlined glyph in the theme color, centred in a fixed
/// column so row titles line up. Status and danger never use this view; they use `StatusTone` colors.
///
/// Sizes come from `DesignTokens.Icon.Spec`. Pass `isActive: false` for an item that is switched off or pending;
/// the glyph turns secondary gray.
struct ListRowIcon: View {
    let icon: String
    let isActive: Bool
    let spec: DesignTokens.Icon.Spec
    @ScaledMetric private var scaledSize: CGFloat
    @ScaledMetric private var scaledColumn: CGFloat
    @ObservedObject private var theme = ThemeManager.shared

    init(icon: String, isActive: Bool = true, style: DesignTokens.Icon.Spec = .listRow) {
        self.icon = icon
        self.isActive = isActive
        self.spec = style
        self._scaledSize = ScaledMetric(wrappedValue: style.pointSize, relativeTo: style.textStyle)
        self._scaledColumn = ScaledMetric(wrappedValue: style.columnWidth, relativeTo: style.textStyle)
    }

    init(_ appIcon: AppIcon, isActive: Bool = true, style: DesignTokens.Icon.Spec = .listRow) {
        self.init(icon: appIcon.symbol, isActive: isActive, style: style)
    }

    /// Grows with Dynamic Type, capped at 1.5× so the glyph never crowds the row text.
    private var size: CGFloat { min(max(scaledSize, spec.pointSize), spec.pointSize * 1.5) }
    private var column: CGFloat { min(max(scaledColumn, spec.columnWidth), spec.columnWidth * 1.5) }

    /// Glyphs much wider than tall read oversized next to tall glyphs at
    /// the same point size (hare, hand, gearshape.2); shrink them a touch
    /// inside the same fixed column so every icon has one optical size.
    private var opticalScale: CGFloat {
        let wide: Set<String> = [
            "hare", "hand.raised", "hand.raised.slash", "hand.tap",
            "gearshape.2", "antenna.radiowaves.left.and.right",
            "arrow.left.arrow.right", "arrow.up.arrow.down",
            "bubble.left.and.bubble.right", "person.2", "person.3",
            "rectangle.3.group", "slider.horizontal.3", "wifi.slash",
            "building.2", "tray.2", "creditcard", "macwindow"
        ]
        return wide.contains(Self.outline(of: icon))
            ? DesignTokens.Layout.iconOpticalScaleWide : 1
    }

    var body: some View {
        Image(systemName: Self.outline(of: icon))
            .font(.system(size: size, weight: spec.weight))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(isActive ? theme.currentColor.color : Color(uiColor: .secondaryLabel))
            .scaleEffect(opticalScale)
            .frame(width: column, height: column, alignment: .center)
            .accessibilityHidden(true)
    }

    /// The outline form of a symbol when SF Symbols has one (`bolt.fill` → `bolt`), otherwise the name itself.
    /// Glyph for a shortcut tile that already draws its own circle: outline form, without a built-in
    /// `.circle` enclosure (`pause.circle.fill` → `pause`), so every tile shows a bare glyph in the same circle.
    static func tileGlyph(of name: String) -> String {
        let outlined = outline(of: name)
        let suffix = ".circle"
        guard outlined.hasSuffix(suffix) else { return outlined }
        let base = String(outlined.dropLast(suffix.count))
        return UIImage(systemName: base) != nil ? base : outlined
    }

    static func outline(of name: String) -> String {
        let suffix = ".fill"
        guard name.hasSuffix(suffix) else { return name }
        let base = String(name.dropLast(suffix.count))
        return UIImage(systemName: base) != nil ? base : name
    }
}

// MARK: - AccountAvatarView

public struct AccountAvatarView: View {
    public let identifier: String
    public let size: CGFloat
    public let showShadow: Bool

    /// Avatar fills: a fixed set of distinct colors, each keeping white initials ≥ 3:1 in both modes.
    /// They tell accounts apart at a glance; feature icons never use them.
    static let palette: [(light: RGBColor, dark: RGBColor)] = [
        (RGBColor(rgb: 0x007AFF), RGBColor(rgb: 0x0A84FF)),
        (RGBColor(rgb: 0xD70015), RGBColor(rgb: 0xFF453A)),
        (RGBColor(rgb: 0xC04B00), RGBColor(rgb: 0xC85A0A)),
        (RGBColor(rgb: 0x8944AB), RGBColor(rgb: 0xA24ED0)),
        (RGBColor(rgb: 0x248A3D), RGBColor(rgb: 0x248A3D)),
        (RGBColor(rgb: 0x5856D6), RGBColor(rgb: 0x5E5CE6)),
        (RGBColor(rgb: 0x6C6C70), RGBColor(rgb: 0x6C6C70))
    ]

    private static let avatarColors: [Color] = palette.map { Color.dynamic(light: $0.light, dark: $0.dark) }

    public init(
        identifier: String,
        size: CGFloat? = nil,
        showShadow: Bool = true
    ) {
        self.identifier = identifier
        self.size = size ?? DesignTokens.Layout.iconDisc
        self.showShadow = showShadow
    }

    public var body: some View {
        let initial = String(identifier.prefix(1)).uppercased()
        let color = AccountAvatarView.color(for: identifier)

        ZStack {
            Circle()
                .fill(color)
                .frame(width: size, height: size)

            Text(initial.isEmpty ? "?" : initial)
                .font(fontSize.weight(DesignTokens.Weight.bold))
                .foregroundStyle(.white)
        }
        .overlay(Circle().strokeBorder(Color.white.opacity(DesignTokens.Opacity.muted), lineWidth: DesignTokens.Stroke.hairline))
        .shadow(color: Color.black.opacity(showShadow ? DesignTokens.Opacity.subtle : DesignTokens.Opacity.hidden),
                radius: DesignTokens.Shadow.smallRadius, x: 0, y: DesignTokens.Shadow.yOffsetSmall)
        .accessibilityHidden(true)
    }

    private var fontSize: Font {
        if size >= 50 {
            return .title2
        } else if size >= 40 {
            return .headline
        } else if size >= 30 {
            return .subheadline
        } else {
            return .caption
        }
    }

    public static func color(for string: String) -> Color {
        guard !string.isEmpty else { return avatarColors[avatarColors.count - 1] }
        return avatarColors[stableIndex(for: string, count: avatarColors.count)]
    }

    /// FNV-1a over the UTF-8 bytes. `String.hashValue` is seeded per process, so it gave a different
    /// avatar color on every launch.
    static func stableIndex(for string: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return Int(hash % UInt64(count))
    }
}
