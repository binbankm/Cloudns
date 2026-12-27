import Combine
import SwiftUI

// MARK: - App Theme Manager

@MainActor
public final class ThemeManager: ObservableObject {
    public static let shared = ThemeManager()

    @AppStorage(AppStorageKey.themeColor)
    private var storedColorKey: String = AppThemeColor.orange.rawValue

    @AppStorage("custom_theme_color_hex")
    private var storedCustomHex: String = "#F38020"

    @Published public var currentColor: AppThemeColor = .orange
    /// The color exactly as picked in the color wheel (shown in the picker).
    @Published public var customColor: Color = .orange
    /// The picked custom color adjusted for readability in light and dark mode (used as the accent).
    @Published public private(set) var customPalette: (light: RGBColor, dark: RGBColor) = (.black, .white)

    private init() {
        let raw = RGBColor(hex: storedCustomHex) ?? RGBColor(red: 0xF3 / 255, green: 0x80 / 255, blue: 0x20 / 255)
        self.customColor = Color(hex: storedCustomHex)
        self.customPalette = Self.readablePalette(for: raw)

        if let theme = AppThemeColor(rawValue: storedColorKey) {
            self.currentColor = theme
        } else {
            self.currentColor = .orange
        }
        shareWithWidgets()
    }

    /// Hands the accent in use to the widgets (light and dark values; status colours stay fixed there).
    private func shareWithWidgets() {
        let pair = currentColor.presetPalette ?? customPalette
        WidgetDataStore.shared.saveTheme(WidgetThemeSnapshot(light: pair.light.hex, dark: pair.dark.hex))
    }

    /// Whether the custom color had to be darkened (light mode) or lightened (dark mode) to stay readable.
    public var customColorWasAdjusted: Bool {
        guard let raw = RGBColor(hex: storedCustomHex) else { return false }
        return customPalette.light != raw || customPalette.dark != raw
    }

    /// Hex of the custom accent as actually used in light and dark mode.
    public var customPaletteHex: (light: String, dark: String) {
        (customPalette.light.hex, customPalette.dark.hex)
    }

    nonisolated static func readablePalette(for raw: RGBColor) -> (light: RGBColor, dark: RGBColor) {
        (
            ColorContrast.readable(raw, on: ColorContrast.lightGroupedBackground),
            ColorContrast.readable(raw, on: ColorContrast.darkCardBackground)
        )
    }

    public func setThemeColor(_ theme: AppThemeColor) {
        guard currentColor != theme else { return }
        HapticManager.selection()
        currentColor = theme
        storedColorKey = theme.rawValue
        shareWithWidgets()
    }

    public func setCustomColor(_ color: Color) {
        customColor = color
        if let hex = color.toHex() {
            storedCustomHex = hex
            if let raw = RGBColor(hex: hex) {
                customPalette = Self.readablePalette(for: raw)
            }
        }
        currentColor = .custom
        storedColorKey = AppThemeColor.custom.rawValue
        shareWithWidgets()
    }
}

// MARK: - Color Hex Conversion

public extension Color {
    init(hex: String) {
        let cleanHex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleanHex).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleanHex.count {
        case 3: // RGB (12-bit)
            (r, g, b) = ((int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: // RGB (24-bit)
            (r, g, b) = (int >> 16, int >> 8 & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (243, 128, 32)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: 1.0
        )
    }

    func toHex() -> String? {
        let uiColor = UIColor(self)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0

        if uiColor.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
        }
        guard let components = uiColor.cgColor.components else { return nil }
        if components.count >= 3 {
            return String(
                format: "#%02X%02X%02X",
                Int(round(components[0] * 255)),
                Int(round(components[1] * 255)),
                Int(round(components[2] * 255))
            )
        } else if components.count >= 1 {
            let gray = Int(round(components[0] * 255))
            return String(format: "#%02X%02X%02X", gray, gray, gray)
        }
        return nil
    }
}
