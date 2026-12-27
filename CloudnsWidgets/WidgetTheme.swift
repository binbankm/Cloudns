import SwiftUI
import UIKit

// MARK: - Widget theme

// Decorative icons and accents follow the app's theme colour; colours that carry meaning (status dots,
// errors, warnings) stay fixed so they read the same whatever theme is picked.

extension WidgetThemeSnapshot {
    /// The accent as a colour that switches with light and dark mode.
    var color: Color {
        let light = Self.uiColor(hex: light) ?? Self.uiColor(hex: Self.standard.light) ?? .systemOrange
        let dark = Self.uiColor(hex: dark) ?? Self.uiColor(hex: Self.standard.dark) ?? .systemOrange
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    /// Parses `#RRGGBB` or `RRGGBB`; `nil` for anything else.
    static func uiColor(hex: String) -> UIColor? {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else { return nil }
        return UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

private struct WidgetAccentKey: EnvironmentKey {
    static let defaultValue = WidgetThemeSnapshot.standard.color
}

extension EnvironmentValues {
    /// Accent for decorative widget icons. Set once at each widget's root with `widgetThemed()`.
    var widgetAccent: Color {
        get { self[WidgetAccentKey.self] }
        set { self[WidgetAccentKey.self] = newValue }
    }
}

extension View {
    /// Applies the theme colour the app shared (orange when it shared none).
    func widgetThemed(_ theme: WidgetThemeSnapshot = WidgetDataStore.shared.theme()) -> some View {
        environment(\.widgetAccent, theme.color)
    }
}

// MARK: - Widget status colours

/// Fixed semantic colours for status, mirroring the app's `StatusTone` palette value for value
/// (the extension is a separate target, so the table lives here too). They never follow the
/// theme colour, and each switches with light/dark mode like the app's.
enum WidgetStatusColor {
    case success
    case warning
    case error
    case inactive

    /// Text/icon colour. `inactive` is `secondaryLabel`, as in the app.
    var color: Color {
        switch self {
        case .success: return Self.dynamic(light: "#146C2E", dark: "#30D158")
        case .warning: return Self.dynamic(light: "#A64B00", dark: "#FF9F0A")
        case .error: return Self.dynamic(light: "#C4140F", dark: "#FF6961")
        case .inactive: return Color(uiColor: .secondaryLabel)
        }
    }

    /// Fill colour for dots and badge tints. `inactive` is `systemGray`, as in the app.
    var fillColor: Color {
        switch self {
        case .inactive: return Color(uiColor: .systemGray)
        default: return color
        }
    }

    private static func dynamic(light: String, dark: String) -> Color {
        let lightColor = WidgetThemeSnapshot.uiColor(hex: light) ?? .systemGray
        let darkColor = WidgetThemeSnapshot.uiColor(hex: dark) ?? .systemGray
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }
}
