import SwiftUI
import UIKit

// MARK: - Theme Color Picker View (Apple HIG)

private let themeContrastNote: LocalizedStringKey =
    "Every color keeps text and controls at a 4.5:1 contrast or more in light and dark mode. Status colors (green, orange, red) never change with the theme."

struct ThemeColorPickerView: View {
    @ObservedObject private var themeManager = ThemeManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var customColor: Color
    @State private var isCustomPickerPresented = false

    /// The colour wheel starts from the colour in use (the raw custom colour when custom is
    /// active), set once here so opening the page cannot trip `onChange` into switching themes.
    @MainActor
    init() {
        let manager = ThemeManager.shared
        _customColor = State(
            initialValue: manager.currentColor == .custom ? manager.customColor : manager.currentColor.color
        )
    }

    /// Nine presets plus the custom disc fill two even rows of five, so no dot sits alone.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.sm), count: 5)

    private var presetThemes: [AppThemeColor] {
        AppThemeColor.allCases.filter { $0 != .custom }
    }

    /// Colour the system picker opens on: tweaking starts from the accent already in use.
    private var pickerStartColor: Color {
        themeManager.currentColor == .custom ? themeManager.customColor : themeManager.currentColor.color
    }

    /// Hex of the accent as drawn in the current appearance (the raw pick for custom).
    private var currentHex: String? {
        if themeManager.currentColor == .custom {
            return themeManager.customColor.toHex()
        }
        let palette = themeManager.currentColor.palette
        return colorScheme == .dark ? palette.dark.hex : palette.light.hex
    }

    var body: some View {
        UnifiedCardPage {
            UnifiedCardSection(
                title: Text("Accent Color"),
                trailing: { EmptyView() },
                content: {
                    UnifiedCardGroup {
                        LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.page) {
                            ForEach(presetThemes) { theme in
                                presetSwatchButton(theme)
                            }
                            customSwatchButton
                        }
                        // Dots stay a compact cluster on iPad instead of stretching across the card.
                        .frame(maxWidth: DesignTokens.Layout.pickerClusterWidth)
                        .frame(maxWidth: .infinity)
                        .unifiedCardRow()
                    }
                },
                footer: {
                    SectionFootnote(
                        text: "Applies to tabs, buttons, toggles, and links."
                    )
                }
            )

            UnifiedCardSection(
                title: Text("Preview"),
                trailing: { EmptyView() },
                content: {
                    UnifiedCardGroup {
                        previewCard
                            .unifiedCardRow()
                    }
                },
                footer: {
                    if themeManager.currentColor == .custom, themeManager.customColorWasAdjusted {
                        let (lightHex, darkHex) = themeManager.customPaletteHex
                        // Same footnote as the note it replaces; no eye glyph
                        // competing with the text it explains.
                        FeatureFooter(
                            text: "Adjusted for readability. Light mode uses \(lightHex), dark mode uses \(darkHex), so text in this color stays at 4.5:1 or more."
                        )
                    } else {
                        SectionFootnote(text: themeContrastNote)
                    }
                }
            )
        }
        .navigationTitle("Theme Color")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isCustomPickerPresented) {
            // A bottom sheet, not a full-screen page: three quarters tall
            // leaves the theme page visible behind it and fits the wheel,
            // grid and sliders; it can still be dragged up to full height.
            CustomColorPickerSheetView(initialColor: pickerStartColor, selection: $customColor)
                .presentationDetents([.fraction(0.75), .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .onChange(of: customColor) { newColor in
            // No haptic or animation here: the colour wheel fires this continuously while
            // dragging, and the accent should follow the finger without lag.
            themeManager.setCustomColor(newColor)
        }
    }

    // MARK: - Swatches

    private func presetSwatchButton(_ theme: AppThemeColor) -> some View {
        let isSelected = themeManager.currentColor == theme
        return Button {
            // Re-tapping the current color changes nothing, so no toast either.
            guard !isSelected else { return }
            // No toast: the accent, ring and preview change in place.
            withAnimation(DesignTokens.Motion.springBouncy) {
                themeManager.setThemeColor(theme)
            }
        } label: {
            swatch(
                fill: AnyShapeStyle(theme.color),
                ring: AnyShapeStyle(Color.primary),
                shadowColor: theme.color,
                isSelected: isSelected
            ) {
                if isSelected {
                    // onAccentColor is black or white, whichever passes 4.5:1 on this fill.
                    Image(systemName: AppSymbol.select)
                        .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.bold))
                        .foregroundStyle(theme.onAccentColor)
                        .transition(.scale.combined(with: .opacity))
                }
            }
        }
        .buttonStyle(.plain)
        // No name under the dot; VoiceOver still gets it, and the preview names the choice.
        .accessibilityLabel(theme.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isSelected ? "Currently selected theme color" : "Double tap to set as theme color")
    }

    private var customSwatchButton: some View {
        let isSelected = themeManager.currentColor == .custom
        let spectrum = AngularGradient(
            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
            center: .center
        )
        return Button {
            HapticManager.impact(.light)
            isCustomPickerPresented = true
        } label: {
            swatch(
                // Selected: the picked colour itself, ringed by the spectrum. Unselected:
                // the spectrum disc, so the custom entry is recognisable at a glance.
                fill: isSelected ? AnyShapeStyle(AppThemeColor.custom.color) : AnyShapeStyle(spectrum),
                ring: AnyShapeStyle(spectrum),
                shadowColor: isSelected ? themeManager.customColor : .black,
                isSelected: isSelected,
                // Bounds the spectrum ring where its yellow stretch meets a light card.
                ringOutline: true
            ) {
                if isSelected {
                    Image(systemName: AppSymbol.select)
                        .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.bold))
                        .foregroundStyle(AppThemeColor.custom.onAccentColor)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    // Dark scrim keeps the white palette glyph readable over the bright
                    // yellow/green stretch of the spectrum.
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(DesignTokens.Opacity.secondary))
                            .frame(width: DesignTokens.Icon.column, height: DesignTokens.Icon.column)
                        Image(systemName: AppSymbol.theme)
                            .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.bold))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Custom Color")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint("Double tap to open color wheel picker")
    }

    /// One pure colour dot. Selection is a ring clear of the fill plus a checkmark, so it
    /// never relies on the fill colour alone; the hairline keeps pale dots defined on the card.
    private func swatch<Center: View>(
        fill: AnyShapeStyle,
        ring: AnyShapeStyle,
        shadowColor: Color,
        isSelected: Bool,
        ringOutline: Bool = false,
        @ViewBuilder center: @escaping () -> Center
    ) -> some View {
        GeometryReader { geo in
            let ringDiameter = min(DesignTokens.Layout.pickerRingDiameter, geo.size.width)
            ZStack {
                if ringOutline {
                    Circle()
                        .strokeBorder(Color.primary.opacity(DesignTokens.Opacity.muted), lineWidth: DesignTokens.Stroke.thin)
                        .frame(width: ringDiameter + DesignTokens.Spacing.xs, height: ringDiameter + DesignTokens.Spacing.xs)
                        .opacity(isSelected ? DesignTokens.Opacity.opaque : DesignTokens.Opacity.hidden)
                        .scaleEffect(isSelected ? 1 : Self.ringScale)
                }

                Circle()
                    .strokeBorder(ring, lineWidth: DesignTokens.Stroke.chart)
                    .frame(width: ringDiameter, height: ringDiameter)
                    .opacity(isSelected ? DesignTokens.Opacity.opaque : DesignTokens.Opacity.hidden)
                    .scaleEffect(isSelected ? 1 : Self.ringScale)

                Circle()
                    .fill(fill)
                    .frame(width: ringDiameter - DesignTokens.Layout.pickerRingInset, height: ringDiameter - DesignTokens.Layout.pickerRingInset)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(DesignTokens.Opacity.subtle), lineWidth: DesignTokens.Stroke.thin)
                    )
                    .shadow(
                        color: shadowColor.opacity(isSelected ? DesignTokens.Opacity.medium : DesignTokens.Opacity.muted),
                        radius: isSelected ? DesignTokens.Shadow.cardRadius : DesignTokens.Shadow.smallRadius,
                        x: DesignTokens.Spacing.none,
                        y: isSelected ? DesignTokens.Shadow.yOffsetRaised : DesignTokens.Shadow.yOffset
                    )

                center()
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.editorMinHeightCompact)
        .contentShape(Rectangle())
        .animation(DesignTokens.Motion.springBouncy, value: isSelected)
        .accessibilityHidden(true)
    }

    /// Unselected ring scale: the fill-to-ring ratio, so the ring grows
    /// exactly onto the fill instead of to an arbitrary factor.
    private static var ringScale: CGFloat {
        (DesignTokens.Layout.pickerRingDiameter - DesignTokens.Layout.pickerRingInset)
            / DesignTokens.Layout.pickerRingDiameter
    }

    // MARK: - Preview

    /// A miniature of the controls the accent drives, drawn straight on the section
    /// card: a second translucent inset card inside it only doubled the padding and
    /// muddied the samples in dark mode. Sample controls only: they must not take
    /// taps or VoiceOver focus.
    private var previewCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            HStack(spacing: DesignTokens.Spacing.md) {
                Circle()
                    .fill(themeManager.currentColor.color)
                    .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                    .shadow(color: themeManager.currentColor.color.opacity(DesignTokens.Opacity.disabled),
                            radius: DesignTokens.Shadow.smallRadius, x: DesignTokens.Spacing.none, y: DesignTokens.Shadow.yOffsetSmall)

                // The choice's name in the accent itself doubles as the accent-text sample;
                // every accent is contrast-tuned to stay at 4.5:1 or more as text.
                Text(themeManager.currentColor.displayName)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)

                Text("Badge")
                    .capsuleBadge(.accent)

                Spacer(minLength: DesignTokens.Spacing.md)

                if let currentHex {
                    Text(verbatim: currentHex)
                        .capsuleBadge(.neutral)
                }
            }

            Divider()

            // One row while it fits; at large text sizes the samples stack
            // instead of truncating each other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignTokens.Spacing.lg) {
                    previewButtons
                    Spacer(minLength: DesignTokens.Spacing.md)
                    previewToggle
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    HStack(spacing: DesignTokens.Spacing.lg) {
                        previewButtons
                    }
                    previewToggle
                }
            }

            ProgressView(value: 0.65)
                .progressViewStyle(.linear)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // The preview uses the same global theme tint as the rest of the app.
    @ViewBuilder
    private var previewButtons: some View {
        Button("Solid Button") {}
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .accentProminentButton()

        Button("Bordered") {}
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .buttonStyle(.bordered)
    }

    private var previewToggle: some View {
        Toggle(isOn: .constant(true)) {
            EmptyView()
        }
        .labelsHidden()
        .fixedSize()
    }
}

// MARK: - Custom Colour Picker Sheet

/// The system colour picker presented directly, instead of a near-invisible `ColorPicker`
/// laid over the custom disc: that picker's tappable well is far smaller than the disc, so
/// most taps on the disc landed on nothing and the custom colour appeared broken. Here the
/// whole disc is a plain button and the picker itself is the sheet, updating live as the
/// user drags around the wheel.
///
/// The picker is embedded in an opaque container pinned to the sheet's edges:
/// `UIColorPickerViewController` expects to be presented itself, and handed to
/// SwiftUI as bare sheet content it renders with a translucent background —
/// the page underneath shows through — and its internal layout overflows the
/// sheet. The container gives it the opaque, full-size surface it assumes.
/// The picker in a bottom sheet with an explicit Done button: the bare
/// system picker offers only swipe-to-dismiss, which is easy to miss and
/// impossible with VoiceOver focus inside the wheel. Done sits in the
/// confirmation position (top trailing); the colour applies live, so Done
/// simply closes. "Done" and "Theme Color" already carry all 12 languages.
private struct CustomColorPickerSheetView: View {
    let initialColor: Color
    @Binding var selection: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CustomColorPickerSheet(initialColor: initialColor, selection: $selection)
                .navigationTitle("Theme Color")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .fontWeight(DesignTokens.Weight.semibold)
                    }
                }
        }
    }
}

private struct CustomColorPickerSheet: UIViewControllerRepresentable {
    let initialColor: Color
    @Binding var selection: Color

    func makeCoordinator() -> Coordinator {
        Coordinator(selection: $selection)
    }

    func makeUIViewController(context: Context) -> ContainerViewController {
        let picker = UIColorPickerViewController()
        picker.delegate = context.coordinator
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(initialColor)
        return ContainerViewController(picker: picker)
    }

    func updateUIViewController(_ container: ContainerViewController, context: Context) {
        // The picker owns the colour while it is on screen; writing the binding back into it
        // would fight the user's drag. Picks flow out through the delegate only.
    }

    final class ContainerViewController: UIViewController {
        private let picker: UIColorPickerViewController

        init(picker: UIColorPickerViewController) {
            self.picker = picker
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .systemBackground
            addChild(picker)
            picker.view.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(picker.view)
            NSLayoutConstraint.activate([
                picker.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                picker.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                picker.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                picker.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
            picker.didMove(toParent: self)
        }
    }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        private let selection: Binding<Color>

        init(selection: Binding<Color>) {
            self.selection = selection
        }

        // Only live picks are reported. `colorPickerViewControllerDidFinish` also fires when
        // the sheet is dismissed untouched, which would silently turn the current preset
        // into a custom colour of the same value.
        func colorPickerViewControllerDidSelectColor(_ viewController: UIColorPickerViewController) {
            selection.wrappedValue = Color(uiColor: viewController.selectedColor)
        }
    }
}
