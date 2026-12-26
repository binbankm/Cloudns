import SwiftUI
import UIKit

// MARK: - App Theme Accent Color Model

/// The user-selectable accent (theme) color.
///
/// Every preset carries a light and a dark value chosen so the accent can be used for text and small
/// icons: at least 4.5:1 (WCAG 2.x AA, normal text) against the light grouped background (#F2F2F7)
/// and against the dark card surface (#2C2C2E). `ThemeContrastTests` checks every preset.
public enum AppThemeColor: String, CaseIterable, Identifiable, Sendable {
    case orange
    case blue
    case green
    case purple
    case indigo
    case teal
    case mint
    case pink
    case red
    case custom

    public var id: String { rawValue }

    public var displayName: LocalizedStringKey {
        switch self {
        case .orange: return "Cloudflare Orange"
        case .blue: return "Aurora Blue"
        case .green: return "Emerald Green"
        case .purple: return "Electric Purple"
        case .indigo: return "Deep Indigo"
        case .teal: return "Cyan Teal"
        case .mint: return "Fresh Mint"
        case .pink: return "Rose Pink"
        case .red: return "Ruby Red"
        case .custom: return "Custom"
        }
    }

    /// Readable light/dark values for a preset. `custom` has none; it is derived from the user's pick.
    public var presetPalette: (light: RGBColor, dark: RGBColor)? {
        func pair(_ light: String, _ dark: String) -> (light: RGBColor, dark: RGBColor)? {
            guard let lightColor = RGBColor(hex: light), let darkColor = RGBColor(hex: dark) else { return nil }
            return (lightColor, darkColor)
        }
        switch self {
        // Values before contrast tuning are listed in CHANGELOG.md.
        case .orange: return pair("#B35004", "#F57F1F")
        case .blue: return pair("#0169DE", "#4095FE")
        case .green: return pair("#017F2E", "#30D158")
        case .purple: return pair("#9F40CC", "#CB67FE")
        case .indigo: return pair("#5856D6", "#8289FF")
        case .teal: return pair("#06788A", "#40C8E0")
        case .mint: return pair("#067A75", "#63E6E2")
        case .pink: return pair("#DA0440", "#FF5B72")
        case .red: return pair("#DD0309", "#FF5E50")
        case .custom: return nil
        }
    }

    /// Light/dark values actually used. For `custom` the user's color is adjusted for readability.
    @MainActor
    public var palette: (light: RGBColor, dark: RGBColor) {
        if let preset = presetPalette { return preset }
        return ThemeManager.shared.customPalette
    }

    /// Values used while the system "Increase Contrast" setting is on (≥ 7:1, WCAG AAA).
    @MainActor
    public var highContrastPalette: (light: RGBColor, dark: RGBColor) {
        ColorContrast.highContrast(palette)
    }

    @MainActor
    public var color: Color {
        let pair = palette
        let high = highContrastPalette
        return Color.dynamic(light: pair.light, dark: pair.dark, highContrastLight: high.light, highContrastDark: high.dark)
    }

    /// Text/icon color for content drawn on a filled accent background (white or black, whichever passes).
    @MainActor
    public var onAccentColor: Color {
        let pair = palette
        let high = highContrastPalette
        return Color.dynamic(
            light: ColorContrast.foreground(on: pair.light),
            dark: ColorContrast.foreground(on: pair.dark),
            highContrastLight: ColorContrast.foreground(on: high.light),
            highContrastDark: ColorContrast.foreground(on: high.dark)
        )
    }
}

extension AppThemeColor {
    /// Accent text on a badge filled with the accent at `ColorContrast.badgeFillOpacity`.
    @MainActor
    public var badgeTextColor: Color {
        let pair = palette
        let high = highContrastPalette
        return Color.dynamic(
            light: ColorContrast.badgeText(pair.light, over: ColorContrast.lightGroupedBackground),
            dark: ColorContrast.badgeText(pair.dark, over: ColorContrast.darkCardBackground),
            highContrastLight: ColorContrast.badgeText(high.light, over: ColorContrast.lightGroupedBackground),
            highContrastDark: ColorContrast.badgeText(high.dark, over: ColorContrast.darkCardBackground)
        )
    }
}

public extension Color {
    /// A color that switches between two sRGB values with the light/dark appearance.
    /// With high-contrast values, those are used while the system "Increase Contrast" setting is on.
    static func dynamic(
        light: RGBColor,
        dark: RGBColor,
        highContrastLight: RGBColor? = nil,
        highContrastDark: RGBColor? = nil
    ) -> Color {
        Color(uiColor: UIColor { trait in
            let isDark = trait.userInterfaceStyle == .dark
            let isHigh = trait.accessibilityContrast == .high
            let value: RGBColor
            switch (isDark, isHigh) {
            case (true, true): value = highContrastDark ?? dark
            case (true, false): value = dark
            case (false, true): value = highContrastLight ?? light
            case (false, false): value = light
            }
            return UIColor(red: value.red, green: value.green, blue: value.blue, alpha: 1)
        })
    }
}
