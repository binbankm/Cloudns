import SwiftUI
import UIKit

// MARK: - App Icon Picker View (Apple HIG)

struct AppIconPickerView: View {
    @ObservedObject private var iconManager = AppIconManager.shared
    @State private var changingOption: AppIconOption?

    /// Five icons fill one even row of five, matching the theme color grid opposite.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: DesignTokens.Spacing.sm), count: 5)

    var body: some View {
        UnifiedCardPage {
            UnifiedCardSection(content: {
                UnifiedCardGroup {
                    VStack(spacing: DesignTokens.Spacing.lg) {
                        LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.page) {
                            ForEach(AppIconOption.allCases) { option in
                                iconItem(option)
                            }
                        }

                        // No name under each icon; the current choice is named once, here.
                        Text(iconManager.currentIcon.displayName)
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(.primary)
                            .id(iconManager.currentIcon)
                            .transition(.opacity)
                    }
                    // Icons stay a compact cluster on iPad instead of stretching across the card.
                    .frame(maxWidth: DesignTokens.Layout.pickerClusterWidth)
                    .frame(maxWidth: .infinity)
                    .unifiedCardRow()
                }
            }, footer: {
                SectionFootnote(text: footerText)
            })
        }
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .animation(DesignTokens.Motion.springBouncy, value: iconManager.currentIcon)
        .onAppear {
            iconManager.syncCurrentIcon()
        }
    }

    private var footerText: LocalizedStringKey {
        // Alternate icons are declared in the installed bundle. When the bundle declares
        // none (for example after some re-signing), the system reports no support; say so
        // plainly instead of leaving taps that silently do nothing.
        iconManager.supportsAlternateIcons
            ? "Changes the icon displayed on your home screen and in notifications."
            : "Alternate icons aren't available in this installation, so the icon can't be changed."
    }

    /// Unselected ring scale: the artwork-to-ring ratio, so the ring grows
    /// exactly onto the artwork instead of to an arbitrary factor.
    private static var ringScale: CGFloat {
        (DesignTokens.Layout.pickerRingDiameter - DesignTokens.Layout.pickerRingInset)
            / DesignTokens.Layout.pickerRingDiameter
    }

    private func iconItem(_ option: AppIconOption) -> some View {
        let isSelected = iconManager.currentIcon == option
        return Button {
            guard !isSelected, !iconManager.isChanging else { return }
            HapticManager.impact(.light)
            changingOption = option
            Task {
                let changed = await iconManager.selectIcon(option)
                changingOption = nil
                if !changed {
                    ToastManager.shared.showError("Couldn't Change App Icon")
                }
            }
        } label: {
            GeometryReader { geo in
                let ringSize = min(DesignTokens.Layout.pickerRingDiameter, geo.size.width)
                ZStack(alignment: .bottomTrailing) {
                    // Selection ring clear of the preview, as on the theme color page, so it
                    // never relies on the icon's own colours alone.
                    RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                        .strokeBorder(Color.primary, lineWidth: DesignTokens.Stroke.chart)
                        .frame(width: ringSize, height: ringSize)
                        .opacity(isSelected ? DesignTokens.Opacity.opaque : DesignTokens.Opacity.hidden)
                        .scaleEffect(isSelected ? 1 : Self.ringScale)

                    Image(option.previewImageName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: ringSize - DesignTokens.Layout.pickerRingInset, height: ringSize - DesignTokens.Layout.pickerRingInset)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous)
                                .strokeBorder(Color.primary.opacity(DesignTokens.Opacity.subtle), lineWidth: DesignTokens.Stroke.thin)
                        )
                        .shadow(
                            color: Color.black.opacity(isSelected ? DesignTokens.Opacity.muted : DesignTokens.Opacity.subtle),
                            radius: isSelected ? DesignTokens.Shadow.cardRadius : DesignTokens.Shadow.smallRadius,
                            x: DesignTokens.Spacing.none,
                            y: isSelected ? DesignTokens.Shadow.yOffsetRaised : DesignTokens.Shadow.yOffset
                        )
                        .overlay {
                            if changingOption == option {
                                ZStack {
                                    RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous)
                                        .fill(Color.black.opacity(DesignTokens.Opacity.medium))
                                    ProgressView()
                                        .tint(.white)
                                }
                            }
                        }
                        .frame(width: ringSize, height: ringSize)
                        .accessibilityHidden(true)

                    if isSelected {
                        SelectionCheckmark(isSelected: true)
                            .background {
                                Circle()
                                    .fill(Color(uiColor: .systemBackground))
                                    .frame(width: DesignTokens.Layout.checkBadge, height: DesignTokens.Layout.checkBadge)
                            }
                            // Inside the cell corner: an outward offset overflowed
                            // the card edge on the last column.
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.editorMinHeightCompact)
            .contentShape(Rectangle())
            .opacity(iconManager.supportsAlternateIcons || isSelected ? DesignTokens.Opacity.opaque : DesignTokens.Opacity.disabled)
            .animation(DesignTokens.Motion.springBouncy, value: isSelected)
        }
        .buttonStyle(.plain)
        .disabled(iconManager.isChanging || !iconManager.supportsAlternateIcons)
        .accessibilityLabel(option.displayName)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint(isSelected ? "Currently selected app icon" : "Double tap to set as app icon")
    }
}

#Preview {
    NavigationStack {
        AppIconPickerView()
    }
}
