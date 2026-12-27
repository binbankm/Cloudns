import SwiftUI
import UIKit

// MARK: - Status tones

/// Fixed semantic colors for status. They never follow the theme color, so a red or green theme can't be
/// mistaken for an error or a success. Every status shown in the app pairs the color with an icon or text.
enum StatusTone: Sendable {
    /// Working / healthy / active.
    case success
    /// Needs attention / pending / degraded.
    case warning
    /// Failed / error / blocked.
    case error
    /// Disabled / paused / unknown.
    case inactive

    var color: Color {
        switch self {
        case .success: return Color(uiColor: .systemGreen)
        case .warning: return Color(uiColor: .systemOrange)
        case .error: return Color(uiColor: .systemRed)
        case .inactive: return Color(uiColor: .systemGray)
        }
    }

    /// Base light/dark values. Light shades are darker than the system colors so text and icons stay readable.
    var palette: (light: RGBColor, dark: RGBColor)? {
        func pair(_ light: String, _ dark: String) -> (light: RGBColor, dark: RGBColor)? {
            guard let lightColor = RGBColor(hex: light), let darkColor = RGBColor(hex: dark) else { return nil }
            return (lightColor, darkColor)
        }
        switch self {
        case .success: return pair("#146C2E", "#30D158")
        case .warning: return pair("#A64B00", "#FF9F0A")
        case .error: return pair("#C4140F", "#FF6961")
        case .inactive: return nil
        }
    }

    /// Text/icon color for the tone: 4.5:1 on grouped backgrounds and on the tone's own badge fill.
    var textColor: Color {
        guard let pair = palette else { return Color(uiColor: .secondaryLabel) }
        return Color.dynamic(
            light: ColorContrast.badgeText(pair.light, over: ColorContrast.lightGroupedBackground),
            dark: ColorContrast.badgeText(pair.dark, over: ColorContrast.darkCardBackground)
        )
    }

    /// Base color for the tint behind a badge (the same shade `textColor` is computed against).
    var fillColor: Color {
        guard let pair = palette else { return Color(uiColor: .systemGray) }
        return Color.dynamic(light: pair.light, dark: pair.dark)
    }

    /// Solid fill for banners with white text: the tone's dark shade in both appearances (≥ 4.5:1 with white).
    var solidFill: Color {
        guard let pair = palette else { return Color(uiColor: .systemGray) }
        return Color.dynamic(light: pair.light, dark: pair.light)
    }

    var symbol: String {
        switch self {
        case .success: return AppSymbol.success
        case .warning: return AppSymbol.warning
        case .error: return AppSymbol.error
        case .inactive: return AppSymbol.paused
        }
    }
}

// MARK: - Threshold ratings

extension StatusTone {
    /// Tone for a value where higher is better (e.g. a propagation percentage).
    static func rating(_ value: Double, successAtLeast success: Double, warningAtLeast warning: Double) -> StatusTone {
        if value >= success { return .success }
        return value >= warning ? .warning : .error
    }

    /// Tone for a value where lower is better (e.g. a latency in milliseconds).
    static func rating(_ value: Double, successBelow success: Double, warningBelow warning: Double) -> StatusTone {
        if value < success { return .success }
        return value < warning ? .warning : .error
    }
}

// MARK: - Theme accent

private struct ThemeAccentKey: EnvironmentKey {
    static let defaultValue: Color = .orange
}

private struct ThemeBadgeTextKey: EnvironmentKey {
    static let defaultValue: Color = .orange
}

private struct ThemeOnAccentKey: EnvironmentKey {
    static let defaultValue: Color = .white
}

extension EnvironmentValues {
    /// Theme accent color, set once at the root next to `.tint`.
    var themeAccent: Color {
        get { self[ThemeAccentKey.self] }
        set { self[ThemeAccentKey.self] = newValue }
    }

    /// Accent text on an accent-tinted badge fill.
    var themeBadgeText: Color {
        get { self[ThemeBadgeTextKey.self] }
        set { self[ThemeBadgeTextKey.self] = newValue }
    }

    /// Foreground for content drawn on a filled theme accent.
    var themeOnAccent: Color {
        get { self[ThemeOnAccentKey.self] }
        set { self[ThemeOnAccentKey.self] = newValue }
    }
}

extension View {
    /// Applies the theme accent at the root: system controls via `.tint`, custom drawing via the environment.
    @MainActor
    func themeAccent(_ theme: AppThemeColor) -> some View {
        self
            .tint(theme.color)
            .environment(\.themeAccent, theme.color)
            .environment(\.themeOnAccent, theme.onAccentColor)
            .environment(\.themeBadgeText, theme.badgeTextColor)
    }

    /// Filled accent button. `.borderedProminent` alone always draws a white label, which fails contrast on
    /// light themes such as mint in dark mode; this keeps the system shape but uses the theme's on-accent color.
    func accentProminentButton() -> some View {
        modifier(AccentProminentButtonModifier())
    }

    /// Colors a small badge or chip: tinted fill plus readable text. Keeps the caller's shape (clip it after).
    func badgeColors(_ tone: BadgeTone) -> some View {
        modifier(BadgeColorsModifier(tone: tone))
    }
}

/// What a badge's color means: the theme accent (decoration), a fixed status tone, or neutral.
enum BadgeTone {
    case accent
    case status(StatusTone)
    case neutral

    static let success = BadgeTone.status(.success)
    static let warning = BadgeTone.status(.warning)
    static let error = BadgeTone.status(.error)
}

private struct BadgeColorsModifier: ViewModifier {
    let tone: BadgeTone
    @Environment(\.themeAccent) private var accent
    @Environment(\.themeBadgeText) private var accentText

    func body(content: Content) -> some View {
        switch tone {
        case .accent:
            content
                .foregroundStyle(accentText)
                .background(accent.opacity(ColorContrast.badgeFillOpacity))
        case .status(let status):
            content
                .foregroundStyle(status.textColor)
                .background(status.fillColor.opacity(ColorContrast.badgeFillOpacity))
        case .neutral:
            content
                .foregroundStyle(.secondary)
                .background(Color(uiColor: .tertiarySystemFill))
        }
    }
}

// MARK: - Readable text for any category color

extension Color {
    /// This color adjusted (darker in light mode, lighter in dark mode) until text in it reaches 4.5:1 on a
    /// 12% tint of itself over the grouped background. For category colors (record types, rule actions,
    /// binding kinds) that are used as badge text; the fill keeps the original color.
    var readableBadgeText: Color {
        let base = UIColor(self)
        return Color(uiColor: UIColor { traits in
            let resolved = base.resolvedColor(with: traits)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            guard resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return resolved }
            let color = RGBColor(red: Double(red), green: Double(green), blue: Double(blue))
            let background = traits.userInterfaceStyle == .dark
                ? ColorContrast.darkCardBackground
                : ColorContrast.lightGroupedBackground
            let text = ColorContrast.badgeText(color, over: background)
            return UIColor(red: text.red, green: text.green, blue: text.blue, alpha: 1)
        })
    }
}

private struct AccentProminentButtonModifier: ViewModifier {
    @Environment(\.themeOnAccent) private var themeOnAccent
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .buttonStyle(.borderedProminent)
            .foregroundStyle(isEnabled ? themeOnAccent : Color.secondary)
    }
}
