import SwiftUI
import UIKit

// MARK: - Page templates: shared building blocks

//
// The five page templates in the redesign plan (list, resource detail "B", edit form "A", feature
// settings, tool) are assembled from the pieces below, so every page gets the same spacing, icon
// style, colors and accessibility. Status colors come from `StatusTone`; everything decorative
// follows the theme accent. All of it works on iOS 16.

// MARK: Layout tokens

/// The only spacing values the templates use. System list insets stay as they are; these cover
/// custom cards drawn inside list rows.
enum LayoutSpacing {
    /// Inner padding of a card (header card, stat tile, tool card).
    static let cardPadding: CGFloat = 14
    /// Gap between cards in a grid.
    static let grid: CGFloat = 10
    /// Gap between a card's lines of text.
    static let textStack: CGFloat = 4
    /// Gap between an icon and the text next to it.
    static let iconText: CGFloat = 12
    /// Minimum tappable size (Apple HIG: 44 × 44 pt).
    static let minTapTarget: CGFloat = 44
    /// Side margin of card pages drawn in a `ScrollView` (matches inset-grouped lists).
    static let page: CGFloat = 16
    /// Gap between sections of a card page.
    static let section: CGFloat = 20
    /// Gap between a section header and its first card.
    static let headerToContent: CGFloat = 8
    /// Extra bottom room so the last card clears the floating tab bar.
    static let tabBarClearance: CGFloat = 32
    /// Widest a card page's column gets on iPad, so lines stay readable in landscape.
    static let readableWidth: CGFloat = 960
}

extension View {
    /// Centers a card page's content and caps its width on iPad; no effect on iPhone.
    func readableContentWidth() -> some View {
        frame(maxWidth: LayoutSpacing.readableWidth)
            .frame(maxWidth: .infinity)
    }
}

// MARK: Keyboard dismissal

/// The one way every page with text input lets the keyboard go: drag the scrollable content
/// down, or tap "Done" in the toolbar above the keyboard. The button is the reliable path —
/// a short form (a sheet with two fields) cannot scroll, and number pads and multi-line
/// editors have no return key that resigns focus — so both halves are always installed
/// together. Resigning the first responder works for any field on the page, so pages do not
/// need a `FocusState` just for this.
///
/// Apply once per page or sheet, on its `Form` / `List` / `ScrollView` (or the container
/// around them when the input sits outside the scrollable area, e.g. `.searchable`).
/// Applying it again in a nested view of the same page would show two "Done" buttons;
/// a sheet presented from the page is a separate presentation and gets its own.
private struct KeyboardDismissibleModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                        )
                    }
                }
            }
    }
}

extension View {
    /// Swipe-to-dismiss plus a keyboard-toolbar "Done" button; see `KeyboardDismissibleModifier`.
    func keyboardDismissible() -> some View {
        modifier(KeyboardDismissibleModifier())
    }
}

/// Column counts for card grids: two on iPhone (compact width), up to four on iPad and in landscape.
enum CardGridLayout {
    static func columns(itemCount: Int, isRegularWidth: Bool, maxRegular: Int = 4) -> Int {
        guard itemCount > 0 else { return 1 }
        let limit = isRegularWidth ? maxRegular : 2
        return max(1, min(limit, itemCount))
    }

    /// Splits items into rows of `columns`, so a `Grid` can size each row to its tallest card.
    static func rows<T>(_ items: [T], columns: Int) -> [[T]] {
        guard columns > 0 else { return [items] }
        return stride(from: 0, to: items.count, by: columns).map { start in
            Array(items[start ..< min(start + columns, items.count)])
        }
    }
}

/// A list row that hosts a custom card: no row background, card spans the row, small vertical gap.
private struct CardRowModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
    }
}

extension View {
    /// Use on a card placed directly inside a `List` section (header card, stat grid, tool grid).
    func cardListRow() -> some View {
        modifier(CardRowModifier())
    }
}

// MARK: Circle action button

/// What a circle action does; destructive actions are drawn in the fixed error red, never the theme color.
enum CircleActionRole: Equatable, Sendable {
    case normal
    case destructive
}

/// Round shortcut button with a caption underneath (header cards, zone quick actions).
/// The whole column is the tap target and is at least 44 pt wide. Toggles pass `state`: the circle
/// fills while on, and a small "On"/"Off" tag sits on its corner.
struct CircleActionButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var role: CircleActionRole = .normal
    /// `true` while the action runs: shows a spinner and ignores taps.
    var isBusy = false
    /// Current on/off value of a toggle; `nil` for one-shot actions or a value not loaded yet.
    var state: Bool?
    let action: () -> Void

    @Environment(\.themeAccent) private var accent
    @Environment(\.themeOnAccent) private var onAccent
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 46

    private var tint: Color {
        role == .destructive ? StatusTone.error.textColor : accent
    }

    /// Glyph color on the filled circle (white on the fixed red, the theme's on-accent otherwise).
    private var onTint: Color {
        role == .destructive ? .white : onAccent
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .fill(state == true ? tint : tint.opacity(0.14))
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: ListRowIcon.tileGlyph(of: systemImage))
                            .font(.system(size: IconSpec.tile.pointSize - 2, weight: IconSpec.tile.weight))
                            .foregroundStyle(state == true ? onTint : tint)
                    }
                }
                .frame(width: min(diameter, 64), height: min(diameter, 64))
                .overlay(alignment: .topTrailing) { stateTag }
                .accessibilityHidden(true)

                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minWidth: LayoutSpacing.minTapTarget, maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(state.map { $0 ? Text("On") : Text("Off") } ?? Text(verbatim: ""))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var stateTag: some View {
        if let state, !isBusy {
            Text(state ? "On" : "Off")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(state ? tint : Color.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color(uiColor: .secondarySystemGroupedBackground)))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .offset(x: 8, y: -4)
        }
    }
}

/// One shortcut in a header card.
struct HeaderAction: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let systemImage: String
    var role: CircleActionRole = .normal
    var isBusy = false
    /// On/off value for a toggle; `nil` for one-shot actions.
    var state: Bool?
    let action: () -> Void
}

/// A value in a header card that copies on tap (nameservers, IDs, URLs).
struct HeaderCopyValue: Identifiable {
    var id: String { value }
    let value: String
    /// Toast shown after copying.
    let copiedToast: LocalizedStringKey
}

// MARK: Resource header card (template B)

/// A status or plan chip in a header card.
struct HeaderBadge {
    enum Style {
        case status(StatusTone)
        case accent
        case neutral
    }

    let text: Text
    let style: Style

    init(_ title: LocalizedStringKey, style: Style) {
        self.text = Text(title)
        self.style = style
    }

    init(verbatim title: String, style: Style) {
        self.text = Text(verbatim: title)
        self.style = style
    }
}

/// Top of a resource detail page: icon, name, one-line summary, up to three chips and up to four
/// circle shortcuts. Below it the page lists "main settings → other settings → identifiers".
struct ResourceHeaderCard: View {
    /// More chips or shortcuts than this don't fit one line on a small iPhone; extra ones are dropped.
    static let maxBadges = 3
    static let maxActions = 4

    /// `nil` hides the icon (the zone page leads with the domain name only).
    let systemImage: String?
    let title: String
    var subtitle: String?
    var badges: [HeaderBadge] = []
    /// Caption above `copyValues`, e.g. "Nameservers".
    var copyValuesTitle: LocalizedStringKey?
    var copyValues: [HeaderCopyValue] = []
    var actions: [HeaderAction] = []

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.cardPadding) {
            HStack(alignment: .top, spacing: LayoutSpacing.iconText) {
                if let systemImage {
                    ListRowIcon(icon: systemImage, style: .tile)
                }
                VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
                    Text(verbatim: title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if let subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    let shown = Self.visible(badges, limit: Self.maxBadges)
                    if !shown.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(shown.indices, id: \.self) { index in
                                badgeView(shown[index])
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }

            if !copyValues.isEmpty {
                copyValuesBlock
            }

            let shownActions = Self.visible(actions, limit: Self.maxActions)
            if !shownActions.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: LayoutSpacing.grid) {
                    ForEach(shownActions) { item in
                        CircleActionButton(
                            title: item.title,
                            systemImage: item.systemImage,
                            role: item.role,
                            isBusy: item.isBusy,
                            state: item.state,
                            action: item.action
                        )
                    }
                }
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveCardSurface()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func badgeView(_ badge: HeaderBadge) -> some View {
        switch badge.style {
        case .status(let tone):
            statusChip(badge.text, tone: tone)
        case .accent:
            chip(badge.text, tone: .accent)
        case .neutral:
            chip(badge.text, tone: .neutral)
        }
    }

    private func statusChip(_ text: Text, tone: StatusTone) -> some View {
        HStack(spacing: 4) {
            Image(systemName: tone.symbol)
                .imageScale(.small)
                .accessibilityHidden(true)
            text.lineLimit(1)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tone.textColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(tone.fillColor.opacity(ColorContrast.badgeFillOpacity)))
        .fixedSize()
    }

    private func chip(_ text: Text, tone: BadgeTone) -> some View {
        text
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .badgeColors(tone)
            .clipShape(Capsule())
            .fixedSize()
    }

    static func visible<T>(_ items: [T], limit: Int) -> [T] {
        Array(items.prefix(max(0, limit)))
    }

    /// Equal-width capsules, two per row (one per row at the largest text sizes is left to wrapping).
    private var copyValuesBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let copyValuesTitle {
                Text(copyValuesTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            let columns = sizeClass == .regular ? min(4, copyValues.count) : min(2, copyValues.count)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(CardGridLayout.rows(copyValues, columns: max(columns, 1)).enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(row) { item in
                            copyCapsule(item)
                        }
                        ForEach(row.count ..< max(columns, 1), id: \.self) { _ in
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
    }

    private func copyCapsule(_ item: HeaderCopyValue) -> some View {
        Button {
            copyToClipboard(item.value, toast: item.copiedToast)
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: item.value)
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: AppSymbol.copy)
                    .font(.caption2)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.value))
        .accessibilityHint(Text("Double-tap to copy"))
    }
}

// MARK: Labeled form rows (template A)

/// An edit-form text field with a visible label on the left and the value on the right.
/// Replaces placeholder-only fields, whose meaning disappears as soon as something is typed.
struct LabeledFormField: View {
    let title: LocalizedStringKey
    /// Optional leading icon, for a field sitting above `FeatureToggleRow`s in the same
    /// section so its label lines up with theirs; drawn by `ListRowIcon` (theme-colored
    /// outline, no tile), exactly as in `FeatureRowLabel`.
    var icon: String?
    @Binding var text: String
    /// Grey example shown while empty.
    var prompt: String = ""
    var keyboard: UIKeyboardType = .default
    /// IDs, IPs, hostnames: monospaced, no autocapitalisation or autocorrection.
    var isTechnical = false
    /// Secrets: masked entry, never autocapitalised or autocorrected.
    var isSecure = false
    /// Overrides the capitalisation derived from `isTechnical`/`isSecure`
    /// (e.g. `.characters` for KV namespace titles).
    var autocapitalization: TextInputAutocapitalization?

    private var resolvedAutocapitalization: TextInputAutocapitalization {
        autocapitalization ?? ((isTechnical || isSecure) ? .never : .sentences)
    }

    var body: some View {
        LabeledContent {
            Group {
                if isSecure {
                    SecureField(text: $text, prompt: Text(verbatim: prompt)) {
                        Text(title)
                    }
                } else {
                    TextField(text: $text, prompt: Text(verbatim: prompt)) {
                        Text(title)
                    }
                }
            }
            .multilineTextAlignment(.trailing)
            .keyboardType(keyboard)
            .font(isTechnical ? .body.monospaced() : .body)
            .textInputAutocapitalization(resolvedAutocapitalization)
            .autocorrectionDisabled(isTechnical || isSecure)
        } label: {
            if let icon {
                HStack(spacing: LayoutSpacing.iconText) {
                    ListRowIcon(icon: icon)
                    Text(title)
                }
            } else {
                Text(title)
            }
        }
    }
}

/// A read-only "label — value" row. Technical values are monospaced and can be copied with a long press.
struct LabeledValueRow: View {
    let title: LocalizedStringKey
    let value: String
    var isTechnical = false
    /// Shown in grey when `value` is empty, instead of a blank row.
    var emptyText: LocalizedStringKey = "Not Set"

    var body: some View {
        LabeledContent {
            if value.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.tertiary)
            } else {
                Text(verbatim: value)
                    .font(isTechnical ? .callout.monospaced() : .body)
                    .displayValue()
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
        } label: {
            Text(title)
        }
        .contextMenu {
            if !value.isEmpty {
                Button {
                    UIPasteboard.general.string = value
                    HapticManager.copied()
                } label: {
                    Label("Copy", systemImage: AppSymbol.copy)
                }
            }
        }
    }
}

/// Trailing checkmark of a selectable option row (app icon, theme): theme-colored, because the
/// row is a choice; unselected rows show nothing so the current choice stands out.
struct SelectionCheckmark: View {
    let isSelected: Bool

    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        if isSelected {
            Image(systemName: AppSymbol.success)
                .font(.title3)
                .foregroundStyle(themeAccent)
                .accessibilityHidden(true)
        }
    }
}

// MARK: Feature page hint

/// The explanation at the top of a feature settings page, collapsed to one line so the settings
/// start right away (replaces the big icon + title + paragraph block).
struct FeatureHint: View {
    let summary: LocalizedStringKey
    var detail: LocalizedStringKey?
    var learnMoreURL: URL?
    @State private var isExpanded = false

    var body: some View {
        if let detail {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    learnMoreLink
                }
                .padding(.top, 4)
            } label: {
                summaryLabel
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                summaryLabel
                learnMoreLink
            }
        }
    }

    private var summaryLabel: some View {
        Label {
            Text(summary)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            ListRowIcon(icon: AppSymbol.info, style: .inline)
        }
    }

    @ViewBuilder
    private var learnMoreLink: some View {
        if let learnMoreURL {
            Link(destination: learnMoreURL) {
                Label("Learn More", systemImage: AppSymbol.documentation)
                    .font(.footnote.weight(.medium))
            }
        }
    }
}

/// Small explanatory text under a settings group, the same everywhere.
struct SectionFootnote: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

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
        let content = VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
            HStack(alignment: .center, spacing: 6) {
                // Fixed glyph box: tall glyphs (bolt) and round ones (globe) keep titles on one line.
                ListRowIcon(icon: item.systemImage, style: .inline)
                    .frame(height: IconSpec.inline.columnWidth)
                item.title
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(verbatim: StatTile.displayValue(item.value))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(item.tone?.textColor ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let caption = item.caption {
                caption
                    .font(.caption2)
                    .foregroundStyle(item.tone?.textColor ?? Color.secondary)
                    .lineLimit(1)
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .adaptiveCardSurface()
        .accessibilityElement(children: .combine)

        if let action = item.action {
            Button(action: action) { content }
                .buttonStyle(.plain)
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
        Grid(horizontalSpacing: LayoutSpacing.grid, verticalSpacing: LayoutSpacing.grid) {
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
        VStack(alignment: .leading, spacing: 8) {
            ListRowIcon(icon: item.systemImage, style: .tile)
            item.title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle = item.subtitle {
                subtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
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
        Grid(horizontalSpacing: LayoutSpacing.grid, verticalSpacing: LayoutSpacing.grid) {
            ForEach(Array(CardGridLayout.rows(items, columns: columns).enumerated()), id: \.offset) { _, row in
                GridRow(alignment: .top) {
                    ForEach(row) { item in
                        NavigationLink {
                            destination(item)
                        } label: {
                            ToolCard(item: item)
                        }
                        .buttonStyle(.plain)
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
