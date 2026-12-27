import SwiftUI

// MARK: Stat tiles (2 × 2 summary)

/// One number in a summary grid. `tone` colors the value only for real status (errors, threats);
/// plain counts stay in the primary text color.
struct StatTileItem: Identifiable {
    let id: String
    /// `Text` so callers can pass a localized key, a resource or a verbatim name.
    let title: Text
    /// Already formatted; `nil` when the value couldn't be loaded (shows "—", never a made-up 0).
    let value: String?
    let systemImage: String
    var caption: Text?
    /// Colors the value (and the caption) only for real status; plain counts leave it `nil`.
    var tone: StatusTone?
    var action: (() -> Void)?
}

struct StatTile: View {
    let item: StatTileItem

    var body: some View {
        let content = VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
            HStack(alignment: .center, spacing: DesignTokens.Spacing.sm) {
                // Fixed glyph box: tall glyphs (bolt) and round ones (globe) keep titles on one line.
                ListRowIcon(icon: item.systemImage, style: .inline)
                    .frame(height: DesignTokens.Icon.Spec.inline.columnWidth)
                item.title
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(DesignTokens.Typography.trackingEyebrow)
                    .textCase(.uppercase)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: StatTile.displayValue(item.value))
                .font(DesignTokens.Typography.statNumber.monospacedDigit())
                .foregroundStyle(item.tone?.textColor ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
            if let caption = item.caption {
                caption
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(item.tone?.textColor ?? Color.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.statTileMinHeight, maxHeight: .infinity, alignment: .topLeading)
        .adaptiveCardSurface()
        .accessibilityElement(children: .combine)

        if let action = item.action {
            Button(action: action) { content }
                .buttonStyle(TemplatePressStyle())
                .accessibilityAddTraits(.isButton)
        } else {
            content
        }
    }

    /// Placeholder for a value that isn't available.
    static let missingValue = "—"

    static func displayValue(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return missingValue }
        return value
    }
}

/// Stat tiles in two columns on iPhone and up to four on iPad; every row is as tall as its tallest tile.
struct StatTileGrid: View {
    let items: [StatTileItem]
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let columns = CardGridLayout.columns(itemCount: items.count, isRegularWidth: sizeClass == .regular)
        Grid(horizontalSpacing: DesignTokens.Spacing.grid, verticalSpacing: DesignTokens.Spacing.grid) {
            ForEach(Array(CardGridLayout.rows(items, columns: columns).enumerated()), id: \.offset) { _, row in
                GridRow(alignment: .top) {
                    ForEach(row) { item in
                        StatTile(item: item)
                    }
                    // Keeps the last row's tiles the same width as the rows above.
                    ForEach(row.count ..< columns, id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
    }
}

// MARK: Tool cards

/// One entry in a tool grid (Tools tab, dashboard shortcuts).
struct ToolCardItem: Identifiable {
    let id: String
    let title: Text
    var subtitle: Text?
    let systemImage: String
}

struct ToolCard: View {
    let item: ToolCardItem

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            HStack(alignment: .top) {
                ListRowIcon(icon: item.systemImage, style: .tile)
                Spacer(minLength: DesignTokens.Spacing.none)
                RowChevron()
            }
            item.title
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle = item.subtitle {
                subtitle
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                    .lineLimit(2)
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.toolCardMinHeight, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        .adaptiveCardSurface()
        .accessibilityElement(children: .combine)
    }
}

/// Tool cards in a two-column grid (three to four on iPad). `destination` builds the page for a tool.
struct ToolCardGrid<Destination: View>: View {
    let items: [ToolCardItem]
    @ViewBuilder let destination: (ToolCardItem) -> Destination
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let columns = CardGridLayout.columns(itemCount: items.count, isRegularWidth: sizeClass == .regular)
        Grid(horizontalSpacing: DesignTokens.Spacing.grid, verticalSpacing: DesignTokens.Spacing.grid) {
            ForEach(Array(CardGridLayout.rows(items, columns: columns).enumerated()), id: \.offset) { _, row in
                GridRow(alignment: .top) {
                    ForEach(row) { item in
                        NavigationLink {
                            destination(item)
                        } label: {
                            ToolCard(item: item)
                        }
                        .buttonStyle(TemplatePressStyle())
                        .accessibilityIdentifier("tool-\(item.id)")
                    }
                    ForEach(row.count ..< columns, id: \.self) { _ in
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
        }
    }
}

// MARK: Press feedback

/// Gentle scale-and-dim while pressed, for card and shortcut buttons drawn with `.plain`
/// (which otherwise gives no feedback at all). Honors Reduce Motion by only dimming.
struct TemplatePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? .none : DesignTokens.Motion.easeOutFast, value: configuration.isPressed)
    }
}
