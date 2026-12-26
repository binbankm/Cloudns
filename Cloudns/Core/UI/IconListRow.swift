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
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    title
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    trailing()
                }
                if let subtitle {
                    subtitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .frame(minHeight: LayoutSpacing.minTapTarget - 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if let tone {
            Image(systemName: systemImage)
                .font(.system(size: IconSpec.listRow.pointSize, weight: .semibold))
                .foregroundStyle(tone.textColor)
                .frame(width: IconSpec.listRow.columnWidth)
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

    init(title: Text, subtitle: Text? = nil, systemImage: String, isActive: Bool = true, tone: StatusTone? = nil) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage, isActive: isActive, tone: tone) {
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
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
                .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 4)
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
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item)
                    .padding(.horizontal, LayoutSpacing.cardPadding)
                    .padding(.vertical, 8)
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
            .padding(.leading, LayoutSpacing.cardPadding + IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            .padding(.trailing, LayoutSpacing.cardPadding)
    }
}

/// Small trailing chevron for card rows (lists draw their own).
struct RowChevron: View {
    var body: some View {
        Image(systemName: AppSymbol.disclosure)
            .font(.caption.weight(.semibold))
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
                .font(.headline.weight(.bold))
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
                        .font(.subheadline.weight(.medium))
                } else if let title {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                        .frame(width: LayoutSpacing.minTapTarget)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: LayoutSpacing.minTapTarget)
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
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: AppSymbol.warning)
                .foregroundStyle(StatusTone.error.textColor)
                .accessibilityHidden(true)
            ErrorMessageText(message, font: .footnote, alignment: .leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StatusTone.error.fillColor.opacity(ColorContrast.badgeFillOpacity))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.fieldCornerRadius, style: .continuous))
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
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
    }
}
