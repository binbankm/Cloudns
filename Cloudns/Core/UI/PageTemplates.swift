import SwiftUI
import UIKit

// MARK: - Page templates: shared building blocks

//
// The five page templates in the redesign plan (list, resource detail "B", edit form "A", feature
// settings, tool) are assembled from the pieces below, so every page gets the same spacing, icon
// style, colors and accessibility. Status colors come from `StatusTone`; everything decorative
// follows the theme accent. All of it works on iOS 16.

extension View {
    /// Centers a card page's content and caps its width on iPad; no effect on iPhone.
    func readableContentWidth() -> some View {
        frame(maxWidth: DesignTokens.Layout.readableWidth)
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
/// Apply once per page or sheet, on its card page / `ScrollView` (or the container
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

extension View {
    /// Legacy no-op: header cards and grids used to need their list-row
    /// insets cleared; on a card page the card already spans the content
    /// column, so there is nothing to clear. Kept so existing call sites
    /// keep compiling while pages move over; new code should not add it.
    func cardListRow() -> some View {
        self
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
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = DesignTokens.Layout.headerIconDiameter

    private var tint: Color {
        role == .destructive ? StatusTone.error.textColor : accent
    }

    /// Glyph color on the filled circle (white on the fixed red, the theme's on-accent otherwise).
    private var onTint: Color {
        role == .destructive ? .white : onAccent
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: DesignTokens.Spacing.md) {
                ZStack {
                    Circle()
                        .fill(state == true ? AnyShapeStyle(tint) : AnyShapeStyle(
                            LinearGradient(
                                colors: [tint.opacity(DesignTokens.Opacity.muted), tint.opacity(DesignTokens.Opacity.faint)],
                                startPoint: .top, endPoint: .bottom
                            )
                        ))
                        .overlay(
                            Circle().strokeBorder(
                                state == true ? Color.white.opacity(DesignTokens.Opacity.muted) : tint.opacity(DesignTokens.Opacity.subtle),
                                lineWidth: DesignTokens.Stroke.hairline
                            )
                        )
                        .shadow(color: state == true ? tint.opacity(DesignTokens.Opacity.medium) : .clear,
                                radius: DesignTokens.Shadow.cardRadius, x: 0, y: DesignTokens.Shadow.yOffset)
                    if isBusy {
                        ProgressView()
                    } else {
                        Image(systemName: ListRowIcon.tileGlyph(of: systemImage))
                            .font(.system(size: DesignTokens.Icon.Spec.tile.pointSize - 2, weight: DesignTokens.Icon.Spec.tile.weight))
                            .foregroundStyle(state == true ? onTint : tint)
                    }
                }
                .frame(width: min(diameter, DesignTokens.Layout.headerIconDiameterMax), height: min(diameter, DesignTokens.Layout.headerIconDiameterMax))
                .overlay(alignment: .topTrailing) { stateTag }
                .accessibilityHidden(true)

                Text(title)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    .allowsTightening(true)
                    // Reserve two lines so one- and two-line captions
                    // (Purge Cache / Under Attack Mode) align evenly.
                    .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.captionTwoLineMinHeight, alignment: .top)
            }
            .frame(minWidth: DesignTokens.Touch.minimum, maxWidth: .infinity, minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(TemplatePressStyle())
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
                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.bold))
                .foregroundStyle(state ? tint : Color.secondary)
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.vertical, DesignTokens.Spacing.xxs)
                .background(Capsule().fill(DesignTokens.Colors.card))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(DesignTokens.Opacity.faint), lineWidth: DesignTokens.Stroke.hairline))
                .offset(x: DesignTokens.Spacing.md, y: -DesignTokens.Spacing.xs)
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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
            HStack(alignment: .top, spacing: DesignTokens.Spacing.iconText) {
                if let systemImage {
                    ListRowIcon(icon: systemImage, style: .tile)
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                    Text(verbatim: title)
                        .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if let subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(DesignTokens.Typography.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(DesignTokens.Typography.lineSpacing)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let shown = Self.visible(badges, limit: Self.maxBadges)
                    if !shown.isEmpty {
                        HStack(spacing: DesignTokens.Spacing.sm) {
                            ForEach(shown.indices, id: \.self) { index in
                                badgeView(shown[index])
                            }
                        }
                        .padding(.top, DesignTokens.Spacing.xxs)
                    }
                }
                Spacer(minLength: DesignTokens.Spacing.none)
            }

            if !copyValues.isEmpty {
                copyValuesBlock
            }

            let shownActions = Self.visible(actions, limit: Self.maxActions)
            if !shownActions.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: DesignTokens.Spacing.grid) {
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
        .padding(DesignTokens.Spacing.cardPadding)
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
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: tone.symbol)
                .imageScale(.small)
                .accessibilityHidden(true)
            text.lineLimit(1)
        }
        .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
        .foregroundStyle(tone.textColor)
        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
        .padding(.horizontal, DesignTokens.Spacing.md)
        .padding(.vertical, DesignTokens.Spacing.xs)
        .background(Capsule().fill(tone.fillColor.opacity(ColorContrast.badgeFillOpacity)))
    }

    private func chip(_ text: Text, tone: BadgeTone) -> some View {
        text
            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
            .lineLimit(1)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .padding(.horizontal, DesignTokens.Spacing.md)
            .padding(.vertical, DesignTokens.Spacing.xs)
            .badgeColors(tone)
            .clipShape(Capsule())
    }

    static func visible<T>(_ items: [T], limit: Int) -> [T] {
        Array(items.prefix(max(0, limit)))
    }

    /// Equal-width capsules, two per row (one per row at the largest text sizes is left to wrapping).
    private var copyValuesBlock: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            if let copyValuesTitle {
                Text(copyValuesTitle)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.secondary)
            }
            // One full-width row per value on compact widths: two columns broke
            // hostnames mid-word (lily.ns.cloudfl/are.com).
            let columns = sizeClass == .regular ? min(2, copyValues.count) : 1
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
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text(verbatim: item.value)
                    .font(DesignTokens.Typography.footnote.monospaced())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                    .allowsTightening(true)
                Spacer(minLength: DesignTokens.Spacing.none)
                Image(systemName: AppSymbol.copy)
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Touch.minimum)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(DesignTokens.Opacity.hairlineLight), lineWidth: DesignTokens.Stroke.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(TemplatePressStyle())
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
            .font(isTechnical ? DesignTokens.Typography.body.monospaced() : DesignTokens.Typography.body)
            .textInputAutocapitalization(resolvedAutocapitalization)
            .autocorrectionDisabled(isTechnical || isSecure)
        } label: {
            if let icon {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    ListRowIcon(icon: icon)
                    Text(title)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(title)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .unifiedCardRow()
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
                Text(verbatim: isTechnical ? value.withBreakOpportunities : value)
                    .font(isTechnical ? DesignTokens.Typography.callout.monospaced() : DesignTokens.Typography.body)
                    .displayValue()
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
        } label: {
            Text(title)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .unifiedCardRow()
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
                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(themeAccent)
                .accessibilityHidden(true)
        }
    }
}

// MARK: Feature page hint

/// The explanation at the top of a feature settings page. One shape on
/// every page — info glyph, summary, optional detail and optional
/// "Learn More" link stacked in the text column — whether or not the page
/// has detail text or a docs link. (It used to be three shapes: a
/// disclosure group with a chevron when detail existed, a bare summary
/// without one, and the link hidden inside the disclosure or shown under
/// the summary depending on the page.)
struct FeatureHint: View {
    let summary: LocalizedStringKey
    var detail: LocalizedStringKey?
    var learnMoreURL: URL?

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: AppSymbol.info, style: .inline)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                Text(summary)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.primary)
                    .lineSpacing(DesignTokens.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail {
                    Text(detail)
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(DesignTokens.Typography.lineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                learnMoreLink
            }
            Spacer(minLength: DesignTokens.Spacing.none)
        }
    }

    @ViewBuilder
    private var learnMoreLink: some View {
        if let learnMoreURL {
            Link(destination: learnMoreURL) {
                HStack(spacing: DesignTokens.Spacing.xs) {
                    Text("Learn More")
                    Image(systemName: AppSymbol.externalLink)
                        .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.semibold))
                        .accessibilityHidden(true)
                }
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .padding(.vertical, DesignTokens.Spacing.xxs)
                .contentShape(Rectangle())
            }
        }
    }
}

/// Small explanatory text under a settings group, the same everywhere.
struct SectionFootnote: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(DesignTokens.Typography.footnote)
            .foregroundStyle(.secondary)
            .lineSpacing(DesignTokens.Typography.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }
}
