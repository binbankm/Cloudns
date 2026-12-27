import SwiftUI

// MARK: - Unified card language (five tab roots)

//
// One card template for every tab root — Dashboard, Domains, Platform, Tools
// and Settings — so the roots no longer split into ScrollView custom cards
// (radius 18) versus system inset-grouped lists (system radius, spacing and
// row insets). The metrics are the ones the ScrollView roots already used:
//
// - page margin `DesignTokens.Spacing.page` (16), section gap `DesignTokens.Spacing.section`
//   (24), header-to-card gap `DesignTokens.Spacing.headerToContent` (8);
// - card surface `adaptiveCardSurface` (radius `DesignTokens.Radius.card`, 18);
// - entry row: icon `DesignTokens.Icon.Spec.listRow` (19 pt glyph in a 28 pt column),
//   title body, subtitle footnote, horizontal padding 16, vertical padding
//   12, minimum height 56, divider indented to where the row text starts.
//
// Data cards (dashboard overview/traffic) and tool grid cards keep their own
// content shapes but share the same card padding (16), radius (18) and title
// hierarchy; the tool tile glyph stays `DesignTokens.Icon.Spec.tile` (22) because a grid
// card has no text column to align with — the larger glyph anchors the card,
// the same role it already had on shortcut tiles.

// MARK: Page container

/// The tab-root page: a `ScrollView` of card sections on the grouped
/// background, capped at the readable width on iPad. Pull-to-refresh is
/// installed only when `onRefresh` is given. The content column is at least
/// one viewport tall so pull-to-refresh and bounce behave the same on a
/// short page (two domains) as on a long one.
struct UnifiedCardPage<Content: View>: View {
    var onRefresh: (() async -> Void)?
    @ViewBuilder var content: () -> Content

    init(
        onRefresh: (() async -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.onRefresh = onRefresh
        self.content = content
    }

    var body: some View {
        // No GeometryReader around the ScrollView: it breaks the large-title
        // navigation bar (title collapses to small centred, first card slides
        // under the bar). The scroll view must be the direct content.
        scrollView
            .background(DesignTokens.Colors.page.ignoresSafeArea())
    }

    @ViewBuilder
    private var scrollView: some View {
        let scroll = ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.top, DesignTokens.Spacing.md)
            .padding(.bottom, DesignTokens.Spacing.tabBarClearance)
            .readableContentWidth()
        }
        if let onRefresh {
            scroll.refreshable { await onRefresh() }
        } else {
            scroll
        }
    }
}

// MARK: Section

/// One section of a card page: the shared section header (footnote semibold,
/// secondary, same spec as `SectionHeaderBar`, but taking `Text` so localized
/// resources work), the card content under it and an optional footer.
/// Header, content and footer are separated by `headerToContent`; sections
/// themselves are separated by the page's `section` spacing.
struct UnifiedCardSection<Trailing: View, Content: View, Footer: View>: View {
    var title: Text?
    /// Plan badge shown right after the title, like row badges; the
    /// trailing slot stays for controls (Clear, counts).
    var titleBadge: PlanBadge?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.headerToContent) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
                    title
                        .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(.secondary)
                        .tracking(DesignTokens.Typography.trackingEyebrow)
                        .accessibilityAddTraits(.isHeader)
                    if let titleBadge {
                        titleBadge
                    }
                    Spacer(minLength: DesignTokens.Spacing.md)
                    trailing()
                        .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                }
                .padding(.horizontal, DesignTokens.Spacing.xs)
            }
            content()
            footer()
                .padding(.horizontal, DesignTokens.Spacing.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension UnifiedCardSection where Trailing == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: @escaping () -> Content) {
        self.init(title: nil, trailing: { EmptyView() }, content: content, footer: { EmptyView() })
    }

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: Text(title), trailing: { EmptyView() }, content: content, footer: { EmptyView() })
    }

    init(title: Text, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content, footer: { EmptyView() })
    }

    init(title: Text, titleBadge: PlanBadge, @ViewBuilder content: @escaping () -> Content) {
        self.init(
            title: title, titleBadge: titleBadge,
            trailing: { EmptyView() }, content: content, footer: { EmptyView() }
        )
    }
}

extension UnifiedCardSection where Footer == EmptyView {
    init(
        title: LocalizedStringKey,
        @ViewBuilder trailing: @escaping () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(title: Text(title), trailing: trailing, content: content, footer: { EmptyView() })
    }
}

extension UnifiedCardSection where Trailing == EmptyView {
    init(
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(title: nil, trailing: { EmptyView() }, content: content, footer: footer)
    }

    /// Titled section with a footer (form fields, settings groups): the
    /// card-page form of `Section { } header: { } footer: { }`.
    init(
        title: LocalizedStringKey,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(title: Text(title), trailing: { EmptyView() }, content: content, footer: footer)
    }

    init(
        title: Text,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(title: title, trailing: { EmptyView() }, content: content, footer: footer)
    }

    init(
        title: Text,
        titleBadge: PlanBadge,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(title: title, titleBadge: titleBadge, trailing: { EmptyView() }, content: content, footer: footer)
    }
}

// MARK: Card group of rows

/// Rows stacked in one card. The caller inserts `UnifiedCardDivider()`
/// between rows and applies `unifiedCardRow()` inside each row's own
/// link/button label, so the whole padded row stays tappable.
/// Lazy, so a card with many rows (the domain list) renders like the
/// `List` it replaced instead of building every row up front.
struct UnifiedCardGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
            content()
        }
        .frame(maxWidth: .infinity)
        .adaptiveCardSurface()
    }
}

/// `UnifiedCardGroup` for a homogeneous list: dividers are inserted between
/// rows automatically. Each row still applies `unifiedCardRow()` itself.
struct UnifiedCardRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        UnifiedCardGroup {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item)
                if index < items.count - 1 {
                    UnifiedCardDivider()
                }
            }
        }
    }
}

/// Divider between rows of a card, indented to where the row text starts
/// (card padding + icon column + icon-text gap) and stopping at the card's
/// inner padding. The icon column scales with Dynamic Type exactly like
/// `ListRowIcon` (capped at 1.5×), so the indent keeps meeting the text.
struct UnifiedCardDivider: View {
    @ScaledMetric(relativeTo: .body) private var scaledColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var column: CGFloat {
        min(max(scaledColumn, DesignTokens.Icon.Spec.listRow.columnWidth), DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
    }

    var body: some View {
        Divider()
            .padding(.leading, DesignTokens.Spacing.cardPadding + column + DesignTokens.Spacing.iconText)
            .padding(.trailing, DesignTokens.Spacing.cardPadding)
    }
}

extension View {
    /// The one entry-row box: horizontal padding 16, vertical padding 12,
    /// minimum height 56, full width, whole box tappable. Apply it inside
    /// the row's link/button label (or around a toggle/picker row) so the
    /// padding is part of the tap target, like a list row.
    func unifiedCardRow() -> some View {
        padding(.horizontal, DesignTokens.Spacing.cardPadding)
            .padding(.vertical, DesignTokens.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.entryRowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
    }
}

// MARK: Entry row

/// What sits at the trailing edge after the value: nothing (toggle, picker,
/// in-place action), a chevron (opens a page) or the external-link arrow
/// (leaves the app).
enum UnifiedRowAccessory {
    case none
    case chevron
    case externalLink
}

/// The one entry row of the tab roots: theme-colored outline icon in the
/// 28 pt column, body title, optional footnote subtitle, optional trailing
/// value/badge and the accessory. Layout metrics mirror `IconListRow`
/// (icon-text gap, title/subtitle stack, vertical inset) so rows built from
/// either component line up; this row adds the trailing value and accessory
/// that card pages must draw themselves (a `List` drew the chevron).
/// Destructive rows (Log Out) use the fixed error red, never the theme color.
/// The row does not include card padding — pair it with `unifiedCardRow()`.
struct UnifiedEntryRow<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    let systemImage: String
    var isActive = true
    var accessory: UnifiedRowAccessory = .chevron
    var isDestructive = false
    /// Plan badge right after the title, like every other row; the
    /// trailing slot stays for values.
    var badge: PlanBadge?
    /// UI-test / screenshot-crawler identifier, kept on the row label.
    var identifier: String?
    @ViewBuilder var trailing: () -> Trailing

    @ScaledMetric(relativeTo: .body) private var destructiveIconColumn = DesignTokens.Icon.Spec.listRow.columnWidth

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            icon
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    title
                        .font(isDestructive ? .body.weight(DesignTokens.Weight.medium) : DesignTokens.Typography.body)
                        .foregroundStyle(isDestructive ? StatusTone.error.textColor : Color.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge {
                        badge.layoutPriority(1)
                    }
                }
                if let subtitle {
                    subtitle
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignTokens.Spacing.md)
            trailing()
            accessoryView
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .modifier(UnifiedOptionalIdentifier(identifier: identifier))
    }

    @ViewBuilder
    private var icon: some View {
        if isDestructive {
            Image(systemName: ListRowIcon.outline(of: systemImage))
                .font(.system(size: DesignTokens.Icon.Spec.listRow.pointSize, weight: DesignTokens.Icon.Spec.listRow.weight))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(StatusTone.error.textColor)
                .frame(width: destructiveIconColumn, height: destructiveIconColumn)
                .accessibilityHidden(true)
        } else {
            ListRowIcon(icon: systemImage, isActive: isActive)
        }
    }

    @ViewBuilder
    private var accessoryView: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .chevron:
            RowChevron()
        case .externalLink:
            Image(systemName: AppSymbol.externalLink)
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .subtleForeground()
                .accessibilityHidden(true)
        }
    }
}

extension UnifiedEntryRow where Trailing == EmptyView {
    init(
        _ title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        systemImage: String,
        isActive: Bool = true,
        accessory: UnifiedRowAccessory = .chevron,
        isDestructive: Bool = false,
        badge: PlanBadge? = nil,
        identifier: String? = nil
    ) {
        self.init(
            title: Text(title),
            subtitle: subtitle.map { Text($0) },
            systemImage: systemImage,
            isActive: isActive,
            accessory: accessory,
            isDestructive: isDestructive,
            badge: badge,
            identifier: identifier
        ) {
            EmptyView()
        }
    }
}

extension UnifiedEntryRow {
    init(
        _ title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        systemImage: String,
        isActive: Bool = true,
        accessory: UnifiedRowAccessory = .chevron,
        isDestructive: Bool = false,
        badge: PlanBadge? = nil,
        identifier: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(
            title: Text(title),
            subtitle: subtitle.map { Text($0) },
            systemImage: systemImage,
            isActive: isActive,
            accessory: accessory,
            isDestructive: isDestructive,
            badge: badge,
            identifier: identifier,
            trailing: trailing
        )
    }
}

/// Applies an accessibility identifier only when one was given.
private struct UnifiedOptionalIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

// MARK: Tool grid card

/// One tool in the Tools tab grid, on the unified card metrics: padding 16,
/// radius 18, title body semibold (the entry-row title size, weighted for a
/// standalone card), subtitle footnote like an entry row. The glyph stays
/// `DesignTokens.Icon.Spec.tile` (22): a grid card has no text column to align with, and
/// the larger glyph anchors the card — the same role as shortcut tiles.
struct UnifiedTileCard: View {
    let item: ToolCardItem

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.iconText) {
            HStack(alignment: .top) {
                ListRowIcon(icon: item.systemImage, style: .tile)
                Spacer(minLength: DesignTokens.Spacing.none)
                RowChevron()
            }
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                item.title
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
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
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.toolCardMinHeight, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        .adaptiveCardSurface()
        .accessibilityElement(children: .combine)
    }
}

/// Tool cards in a two-column grid (three to four on iPad), same column
/// rules and identifiers as the previous tool grid.
struct UnifiedToolCardGrid<Destination: View>: View {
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
                            UnifiedTileCard(item: item)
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

// MARK: Inline load status card

/// Card form of `InlineLoadStatusSection` for card pages: a progress row on
/// first load, a retryable error card when loading failed, nothing once data
/// is on screen. Same strings and behavior as the list-section version.
struct UnifiedLoadStatusCard: View {
    let isLoading: Bool
    let hasFetchedData: Bool
    let errorMessage: String?
    var onRetry: () -> Void

    var body: some View {
        if let errorMessage, !isLoading {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                Label("Some details could not be loaded", systemImage: AppSymbol.warning)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(StatusTone.warning.textColor)
                ErrorMessageText(errorMessage, font: .footnote, alignment: .leading)
                Button("Try Again", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
            }
            .padding(DesignTokens.Spacing.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveCardSurface()
        } else if isLoading && !hasFetchedData {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                ProgressView()
                Text("Loading…")
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: DesignTokens.Spacing.none)
            }
            .unifiedCardRow()
            .adaptiveCardSurface()
        }
    }
}

extension View {
    /// Sheet page background; `presentationBackground` needs iOS 16.4,
    /// older systems keep the content's own page background.
    @ViewBuilder
    func sheetPageBackground() -> some View {
        if #available(iOS 16.4, *) {
            presentationBackground(DesignTokens.Colors.page)
        } else {
            self
        }
    }
}
