import SwiftUI

// MARK: - Theme Color Picker View (Apple HIG)

private let themeContrastNote: LocalizedStringKey =
    "Every color keeps text and controls at a 4.5:1 contrast or more in light and dark mode. Status colors (green, orange, red) never change with the theme."

struct ThemeColorPickerView: View {
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var customColor: Color

    /// The colour wheel starts from the colour in use (the raw custom colour when custom is
    /// active), set once here so opening the page cannot trip `onChange` into switching themes.
    @MainActor
    init() {
        let manager = ThemeManager.shared
        _customColor = State(
            initialValue: manager.currentColor == .custom ? manager.customColor : manager.currentColor.color
        )
    }

    private let columns = [
        GridItem(.adaptive(minimum: 72, maximum: 100), spacing: LayoutSpacing.page)
    ]

    private var presetThemes: [AppThemeColor] {
        AppThemeColor.allCases.filter { $0 != .custom }
    }

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: columns, spacing: LayoutSpacing.page) {
                    // 1. Preset Classic Themes (9 Colors)
                    ForEach(presetThemes) { theme in
                        Button {
                            // Re-tapping the current color changes nothing, so no toast either.
                            guard themeManager.currentColor != theme else { return }
                            HapticManager.impact(.light)
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                themeManager.setThemeColor(theme)
                                ToastManager.shared.showSuccess("Theme Color Updated")
                            }
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    Circle()
                                        .fill(theme.color)
                                        .frame(width: 48, height: 48)
                                        .shadow(color: theme.color.opacity(0.3), radius: 4, x: 0, y: 2)

                                    if themeManager.currentColor == theme {
                                        Image(systemName: AppSymbol.select)
                                            .font(.headline.weight(.bold))
                                            .foregroundStyle(theme.onAccentColor)
                                            .transition(.scale.combined(with: .opacity))
                                    }
                                }

                                Text(theme.displayName)
                                    .font(.caption.weight(themeManager.currentColor == theme ? .bold : .medium))
                                    .foregroundStyle(themeManager.currentColor == theme ? .primary : .secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .padding(.vertical, 4)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(theme.displayName)
                        .accessibilityAddTraits(themeManager.currentColor == theme ? [.isSelected] : [])
                        .accessibilityHint(themeManager.currentColor == theme ? "Currently selected theme color" : "Double tap to set as theme color")
                    }

                    // 2. Custom Color Spectrum Wheel Disc (10th Item)
                    customColorWheelItem
                }
                .padding(.vertical, 8)
            } header: {
                Text("Accent Color")
            } footer: {
                SectionFootnote(
                    text: "Controls the global accent color across navigation bars, tabs, toggles, buttons, and interactive controls."
                )
            }

            Section {
                // Preview only: the sample controls must not take taps or VoiceOver focus.
                // Text first, controls second, and the custom hex on the text line: putting
                // it after the toggle squeezed four fixed-size controls into one row.
                HStack(spacing: 8) {
                    Text("Accent text")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text("Badge")
                        .capsuleBadge(.accent)
                    Spacer()
                    if themeManager.currentColor == .custom, let hex = themeManager.customColor.toHex() {
                        Text(verbatim: hex)
                            .font(.caption.monospaced().weight(.semibold))
                            .capsuleBadge(.neutral)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                HStack(spacing: 12) {
                    // The preview uses the same global theme tint as the rest of the app.
                    Button("Solid Button") {}
                        .lineLimit(1)
                        .fixedSize()
                        .accentProminentButton()

                    Button("Bordered") {}
                        .lineLimit(1)
                        .fixedSize()
                        .buttonStyle(.bordered)

                    Spacer()

                    Toggle(isOn: .constant(true)) {
                        EmptyView()
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 4)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            } header: {
                Text("Preview")
            } footer: {
                if themeManager.currentColor == .custom, themeManager.customColorWasAdjusted {
                    let (lightHex, darkHex) = themeManager.customPaletteHex
                    // Same footnote size and color as the note it replaces.
                    Label {
                        Text("Adjusted for readability. Light mode uses \(lightHex), dark mode uses \(darkHex), so text in this color stays at 4.5:1 or more.")
                    } icon: {
                        Image(systemName: AppSymbol.reveal)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    SectionFootnote(text: themeContrastNote)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Theme Color")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: customColor) { newColor in
            // No haptic here: the colour wheel fires this continuously while dragging.
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                themeManager.setCustomColor(newColor)
            }
        }
    }

    // MARK: - Custom Color Wheel Disc

    private var customColorWheelItem: some View {
        VStack(spacing: 8) {
            ZStack {
                if themeManager.currentColor == .custom {
                    Circle()
                        .fill(AppThemeColor.custom.color)
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    AngularGradient(
                                        colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                        center: .center
                                    ),
                                    lineWidth: 3
                                )
                        )
                        .shadow(color: themeManager.customColor.opacity(0.35), radius: 4, x: 0, y: 2)

                    Image(systemName: AppSymbol.select)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppThemeColor.custom.onAccentColor)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                center: .center
                            )
                        )
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                        )
                        .overlay(
                            Image(systemName: AppSymbol.theme)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.4), radius: 2)
                        )
                        .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
                }

                // Native ColorPicker overlay covering the entire touch area
                ColorPicker("Custom Color", selection: $customColor, supportsOpacity: false)
                    .labelsHidden()
                    .opacity(0.015)
            }
            .frame(width: 48, height: 48)

            Text("Custom")
                .font(.caption.weight(themeManager.currentColor == .custom ? .bold : .medium))
                .foregroundStyle(themeManager.currentColor == .custom ? .primary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 4)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Custom Color")
        .accessibilityAddTraits(themeManager.currentColor == .custom ? [.isSelected] : [])
        .accessibilityHint("Double tap to open color wheel picker")
    }
}
