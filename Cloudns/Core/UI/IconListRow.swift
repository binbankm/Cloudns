import SwiftUI

// MARK: - Icon list row

/// The standard row of the app: theme-colored outline icon, title, optional one-line summary and
/// optional trailing badges. Use it as the label of a `NavigationLink` or `Button` inside a `List`,
/// or inside a `CardSection` on card pages. Status rows pass `tone` so the icon uses the fixed
/// status color instead of the theme accent.
struct IconListRow<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    let systemImage: String
    var isActive = true
    var tone: StatusTone?
    var subtitleLineLimit = 2
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            icon
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    title
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    // Badges sit right after the title and keep full width.
                    trailing().layoutPriority(1)
                }
                if let subtitle {
                    subtitle
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                        .lineLimit(subtitleLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignTokens.Spacing.none)
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .frame(minHeight: DesignTokens.Touch.minimum)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if let tone {
            Image(systemName: systemImage)
                .font(.system(size: DesignTokens.Icon.Spec.listRow.pointSize, weight: DesignTokens.Icon.Spec.listRow.weight))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tone.textColor)
                .frame(width: DesignTokens.Icon.Spec.listRow.columnWidth, height: DesignTokens.Icon.Spec.listRow.columnWidth)
                .accessibilityHidden(true)
        } else {
            ListRowIcon(icon: systemImage, isActive: isActive)
        }
    }
}

extension IconListRow where Trailing == EmptyView {
    init(_ title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, systemImage: String, isActive: Bool = true) {
        self.init(title: Text(title), subtitle: subtitle.map { Text($0) }, systemImage: systemImage, isActive: isActive) {
            EmptyView()
        }
    }

    init(
        title: Text, subtitle: Text? = nil, systemImage: String,
        isActive: Bool = true, tone: StatusTone? = nil, subtitleLineLimit: Int = 2
    ) {
        self.init(
            title: title, subtitle: subtitle, systemImage: systemImage,
            isActive: isActive, tone: tone, subtitleLineLimit: subtitleLineLimit
        ) {
            EmptyView()
        }
    }
}

// MARK: - Card sections (pages drawn outside a List)

/// Section title with an optional trailing control ("Clear", "All", "Search Settings", a count).
/// Matches the look of an inset-grouped list header so card pages and list pages read the same.
struct SectionHeaderBar<Trailing: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.secondary)
                .tracking(DesignTokens.Typography.trackingEyebrow)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: DesignTokens.Spacing.md)
            trailing()
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
        }
        .padding(.horizontal, DesignTokens.Spacing.xs)
    }
}

extension SectionHeaderBar where Trailing == EmptyView {
    init(_ title: LocalizedStringKey) {
        self.init(title: title) { EmptyView() }
    }
}

/// Rows stacked in one card with inset dividers, like an inset-grouped list section.
struct CardRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item)
                    .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                    .padding(.vertical, DesignTokens.Spacing.lg)
                if index < items.count - 1 {
                    CardRowDivider()
                }
            }
        }
        .adaptiveCardSurface()
    }
}

/// Divider between rows of a card: starts where the row text starts and stops at the card's inner
/// padding, so card lists read the same everywhere.
struct CardRowDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, DesignTokens.Spacing.cardPadding + DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            .padding(.trailing, DesignTokens.Spacing.cardPadding)
    }
}

/// Small trailing chevron for card rows (lists draw their own).
struct RowChevron: View {
    var body: some View {
        Image(systemName: AppSymbol.disclosure)
            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
            .subtleForeground()
            .accessibilityHidden(true)
    }
}

// MARK: - App shell rows (onboarding, login)

/// The app name with its cloud glyph, theme-colored, at the top of the onboarding pages.
struct AppBrandLabel: View {
    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        Label {
            Text(verbatim: "Cloudns")
                .font(DesignTokens.Typography.headline.weight(DesignTokens.Weight.bold))
        } icon: {
            Image(systemName: AppSymbol.cloud)
                .foregroundStyle(themeAccent)
                .accessibilityHidden(true)
        }
        .labelStyle(.titleAndIcon)
    }
}

/// A quiet text (or icon-only) button for a shell top bar: Skip, Close, back to the introduction.
/// Gray, at least 44 pt tall, plain style so it never takes the theme tint.
struct ShellBarButton: View {
    var title: LocalizedStringKey?
    var systemImage: String?
    var accessibilityLabel: LocalizedStringKey?
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.impact(.light)
            action()
        } label: {
            Group {
                if let title, let systemImage {
                    Label(title, systemImage: systemImage)
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                } else if let title {
                    Text(title)
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                        .padding(.horizontal, DesignTokens.Spacing.lg)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .frame(width: DesignTokens.Touch.minimum)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel.map { Text($0) } ?? title.map { Text($0) } ?? Text(verbatim: ""))
    }
}

/// An error shown in place on a shell page (login): fixed error red, warning glyph, raw server
/// text folded under "Details" by `ErrorMessageText`.
struct ErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.lg) {
            Image(systemName: AppSymbol.warning)
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(StatusTone.error.textColor)
                .accessibilityHidden(true)
            ErrorMessageText(message, font: .footnote, alignment: .leading)
        }
        .padding(DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StatusTone.error.fillColor.opacity(ColorContrast.badgeFillOpacity))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous)
                .strokeBorder(StatusTone.error.textColor.opacity(DesignTokens.Opacity.muted), lineWidth: DesignTokens.Stroke.hairline)
        )
        .onAppear {
            HapticManager.error()
        }
    }
}

/// Centered gray caption with a glyph under a shell form ("Protected by Apple Keychain Isolation").
struct ShellCaptionLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
    }
}
