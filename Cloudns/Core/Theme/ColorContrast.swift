import Foundation

// MARK: - Color Contrast (WCAG 2.x)

/// An opaque sRGB color with 0...1 components, used for contrast math.
///
/// Kept free of SwiftUI/UIKit so the accessibility rules can be unit tested.
public struct RGBColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(max(red, 0), 1)
        self.green = min(max(green, 0), 1)
        self.blue = min(max(blue, 0), 1)
    }

    /// Parses `#RRGGBB` or `RRGGBB`. Returns nil for anything else.
    public init?(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// `0xRRGGBB`.
    public init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }

    public var hex: String {
        String(
            format: "#%02X%02X%02X",
            Int((red * 255).rounded()),
            Int((green * 255).rounded()),
            Int((blue * 255).rounded())
        )
    }

    /// Relative luminance as defined by WCAG 2.x.
    public var relativeLuminance: Double {
        func channel(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    public static let white = RGBColor(red: 1, green: 1, blue: 1)
    public static let black = RGBColor(red: 0, green: 0, blue: 0)
}

public enum ColorContrast {
    /// WCAG AA minimum for normal-size text.
    public static let minimumTextRatio = 4.5
    /// WCAG AA minimum for large text and user-interface components.
    public static let minimumGraphicRatio = 3.0
    /// WCAG AAA (enhanced) minimum for normal text, used when the system "Increase Contrast" setting is on.
    public static let enhancedTextRatio = 7.0

    /// The lightest grouped background the accent is drawn on in light mode (systemGroupedBackground, #F2F2F7).
    public static let lightGroupedBackground = RGBColor(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF7 / 255)
    /// The lightest card surface the accent is drawn on in dark mode (tertiarySystemGroupedBackground, #2C2C2E).
    public static let darkCardBackground = RGBColor(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)

    public static func ratio(_ first: RGBColor, _ second: RGBColor) -> Double {
        let lighter = max(first.relativeLuminance, second.relativeLuminance)
        let darker = min(first.relativeLuminance, second.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// White or black, whichever reads better on a filled `background`.
    public static func foreground(on background: RGBColor) -> RGBColor {
        ratio(.white, background) >= ratio(.black, background) ? .white : .black
    }

    /// Moves `color` toward black (light mode) or white (dark mode) in small steps, keeping its hue,
    /// until it reaches `target` contrast against `background`. Returns the input unchanged when it already passes.
    public static func readable(
        _ color: RGBColor,
        on background: RGBColor,
        target: Double = minimumTextRatio
    ) -> RGBColor {
        guard ratio(color, background) < target else { return color }
        let towardLight = background.relativeLuminance < 0.5
        let anchor: RGBColor = towardLight ? .white : .black
        var amount = 0.0
        var candidate = color
        while amount < 1, ratio(candidate, background) < target {
            amount += 0.01
            candidate = mix(color, anchor, amount: amount)
        }
        return candidate
    }

    /// High-contrast variant of a light/dark accent pair: each side pushed to `enhancedTextRatio`
    /// against the background it is drawn on, keeping the hue.
    public static func highContrast(_ pair: (light: RGBColor, dark: RGBColor)) -> (light: RGBColor, dark: RGBColor) {
        (readable(pair.light, on: lightGroupedBackground, target: enhancedTextRatio),
         readable(pair.dark, on: darkCardBackground, target: enhancedTextRatio))
    }

    /// Opacity of the tinted fill behind badges and chips (`Color.opacity(badgeFillOpacity)`).
    public static let badgeFillOpacity = 0.12

    /// Text color for a badge whose fill is `color` at `badgeFillOpacity` over `background`.
    public static func badgeText(_ color: RGBColor, over background: RGBColor) -> RGBColor {
        readable(color, on: mix(background, color, amount: badgeFillOpacity))
    }

    static func mix(_ from: RGBColor, _ to: RGBColor, amount: Double) -> RGBColor {
        let clamped = min(max(amount, 0), 1)
        return RGBColor(
            red: from.red + (to.red - from.red) * clamped,
            green: from.green + (to.green - from.green) * clamped,
            blue: from.blue + (to.blue - from.blue) * clamped
        )
    }
}
