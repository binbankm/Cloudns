import SwiftUI

// MARK: - Feature settings page rows

//
// SSL/TLS, Caching, Security, Speed, Network, Scrape Shield and Advanced share one layout:
// a collapsible one-line hint on top, groups whose explanation sits in the footer, and rows
// that show only an outline icon, the name and the current value. Selectable values use the
// theme color; switches, chevrons and external-link arrows sit in the same trailing spot.
// A setting Cloudflare could not return shows "Unknown" and cannot be changed, so nothing is
// written over a state the app never saw.

/// Leading part of every feature row: theme-colored outline icon and the setting name.
struct FeatureRowLabel: View {
    let title: LocalizedStringKey
    let icon: String
    /// Optional one-line explanation under the title, in the same caption style as `IconListRow`.
    var subtitle: Text?
    /// Plan tier badge after the name, for features that depend on the zone's plan.
    var badge: PlanBadge?
    /// UI-test / screenshot-crawler identifier (Settings rows pass `settings-<symbol>`).
    var identifier: String?

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: icon)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    // Title wraps/shrinks first; the plan badge keeps its
                    // full width (it truncated to "托…" next to the switch).
                    Text(title)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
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
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .modifier(OptionalAccessibilityIdentifier(identifier: identifier))
    }
}

/// Applies an accessibility identifier only when one was given, so plain rows keep none.
private struct OptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

/// Plan gate and "couldn't read" state for rows backed by a zone setting; rows backed by another
/// endpoint (no setting id) are left as they are.
private struct OptionalZoneSettingGate: ViewModifier {
    let settingId: String?
    let zoneId: String

    func body(content: Content) -> some View {
        if let settingId {
            content.zoneSettingGate(settingId, zoneId: zoneId)
        } else {
            content
        }
    }
}

/// Grey "Unknown" value for a setting that could not be read.
private struct FeatureUnknownRow: View {
    let title: LocalizedStringKey
    let icon: String
    var subtitle: Text?
    var badge: PlanBadge?
    var identifier: String?

    var body: some View {
        LabeledContent {
            Text("Unknown")
                .displayValue()
        } label: {
            FeatureRowLabel(title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier)
        }
    }
}

/// An on/off zone setting.
struct FeatureToggleRow: View {
    let title: LocalizedStringKey
    let icon: String
    /// Cloudflare zone setting id, used for the plan gate and the "couldn't read" state;
    /// `nil` for switches backed by another endpoint.
    let settingId: String?
    /// Only used with `settingId`; rows backed by local state leave it empty.
    var zoneId: String = ""
    let isOn: Bool
    /// `false` while the page has no data yet or a write is in flight.
    var isReady = true
    var subtitle: Text?
    var badge: PlanBadge?
    var identifier: String?
    let onChange: (Bool) -> Void

    @ObservedObject private var reads = ZoneSettingReadStatus.shared

    var body: some View {
        Group {
            if let settingId, reads.didFail(settingId, zoneId: zoneId) {
                FeatureUnknownRow(title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier)
            } else {
                Toggle(isOn: Binding(
                    get: { isOn },
                    set: { newValue in
                        guard isReady else { return }
                        HapticManager.selection()
                        onChange(newValue)
                    }
                )) {
                    FeatureRowLabel(title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier)
                }
                // System-standard switch size on every row; a larger
                // control size squeezed the title and badge.
                .toggleStyle(.switch)
                .controlSize(.regular)
                .disabled(!isReady)
            }
        }
        .unifiedCardRow()
        .modifier(OptionalZoneSettingGate(settingId: settingId, zoneId: zoneId))
    }
}

extension FeatureToggleRow {
    /// A switch that writes through `viewModel` and confirms with a toast naming the new state;
    /// a failed write shows the view model's error instead.
    @MainActor
    init(
        title: LocalizedStringKey,
        icon: String,
        settingId: String?,
        zoneId: String,
        isOn: Bool,
        isReady: Bool,
        subtitle: Text? = nil,
        badge: PlanBadge? = nil,
        viewModel: BaseLoadableViewModel,
        onToast: LocalizedStringKey,
        offToast: LocalizedStringKey,
        write: @escaping (Bool) async -> Void
    ) {
        self.init(
            title: title, icon: icon, settingId: settingId, zoneId: zoneId,
            isOn: isOn, isReady: isReady, subtitle: subtitle, badge: badge
        ) { newValue in
            viewModel.runWrite(successToast: newValue ? onToast : offToast) { await write(newValue) }
        }
    }
}

/// One choice in a `FeaturePickerRow` / `DropdownMenuRow`. The title is a localized
/// key for named values, verbatim text for user/API names (worker, pool, domain …)
/// that must never be looked up as a key, or a ready-made `Text` for labels built
/// elsewhere (`APIValueLabel`, tool option labels).
struct FeatureOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: LocalizedStringKey
    private let verbatimTitle: String?
    private let textTitle: Text?

    init(value: Value, title: LocalizedStringKey) {
        self.value = value
        self.title = title
        verbatimTitle = nil
        textTitle = nil
    }

    init(value: Value, verbatim: String) {
        self.value = value
        title = ""
        verbatimTitle = verbatim
        textTitle = nil
    }

    init(value: Value, titleText: Text) {
        self.value = value
        title = ""
        verbatimTitle = nil
        textTitle = titleText
    }

    var id: Value { value }

    var titleText: Text {
        if let textTitle { return textTitle }
        if let verbatimTitle { return Text(verbatim: verbatimTitle) }
        return Text(title)
    }
}

extension FeatureOption where Value == String {
    /// A runtime-loaded choice: its title is a localized key unless the choice
    /// marks it verbatim (script names, certificate ids …).
    init(choice: ResourceChoice) {
        if choice.isVerbatim {
            self.init(value: choice.value, verbatim: choice.title)
        } else {
            self.init(value: choice.value, title: LocalizedStringKey(choice.title))
        }
    }
}

/// A zone setting with a few named values, shown as a menu whose current value is theme-colored.
struct FeaturePickerRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    let icon: String
    /// Cloudflare zone setting id; `nil` for values backed by another endpoint.
    let settingId: String?
    /// Only used with `settingId`; rows backed by local state leave it empty.
    var zoneId: String = ""
    let selection: Value
    let options: [FeatureOption<Value>]
    var isReady = true
    var subtitle: Text?
    var badge: PlanBadge?
    var identifier: String?
    let onChange: (Value) -> Void

    @ObservedObject private var reads = ZoneSettingReadStatus.shared

    var body: some View {
        Group {
            if let settingId, reads.didFail(settingId, zoneId: zoneId) {
                FeatureUnknownRow(title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier)
            } else {
                DropdownMenuRow(
                    title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier,
                    selection: selection, options: options, isDisabled: !isReady, onChange: onChange
                )
            }
        }
        .unifiedCardRow()
        .modifier(OptionalZoneSettingGate(settingId: settingId, zoneId: zoneId))
    }
}

/// A row that opens a sub-page, with its current value (if any) and the system chevron.
struct FeatureLinkRow<Destination: View>: View {
    let title: LocalizedStringKey
    let icon: String
    /// Read-only summary value, shown gray; selectable values belong in `FeaturePickerRow`.
    var value: Text?
    var identifier: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
                Spacer(minLength: DesignTokens.Spacing.md)
                if let value {
                    value
                        .displayValue()
                }
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
    }
}

/// A link row whose trailing side is more than a plain value (a theme-color dot plus its name).
struct FeatureTrailingLinkRow<Trailing: View, Destination: View>: View {
    let title: LocalizedStringKey
    let icon: String
    var identifier: String?
    @ViewBuilder let trailing: () -> Trailing
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
                Spacer(minLength: DesignTokens.Spacing.md)
                trailing()
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
    }
}

/// A row that runs an action in place (clear cache, manage accounts), with a trailing value
/// and, where the action opens a sheet, the chevron drawn by the caller.
struct FeatureButtonRow<Trailing: View>: View {
    let title: LocalizedStringKey
    let icon: String
    var identifier: String?
    @ViewBuilder let trailing: () -> Trailing
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.selection()
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
                Spacer(minLength: DesignTokens.Spacing.md)
                trailing()
            }
            .unifiedCardRow()
        }
        // Plain style keeps the row in the normal text colors instead of the button tint.
        .buttonStyle(.plain)
    }
}

/// A row that opens a web page outside the app, with the external-link arrow in the trailing spot.
struct FeatureExternalLinkRow: View {
    let title: LocalizedStringKey
    let icon: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: DesignTokens.Spacing.md) {
                FeatureRowLabel(title: title, icon: icon)
                Spacer(minLength: DesignTokens.Spacing.md)
                Image(systemName: AppSymbol.externalLink)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                    .subtleForeground()
                    .accessibilityHidden(true)
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
    }
}

/// A destructive action row (purge everything, remove site, sign out): red glyph in the icon
/// column and red title, with a spinner while the action runs. Red is the danger meaning, so it
/// does not follow the theme color.
struct FeatureDestructiveRow: View {
    let title: LocalizedStringKey
    let icon: String
    var isRunning = false
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var iconColumn = DesignTokens.Icon.Spec.listRow.columnWidth

    var body: some View {
        Button {
            HapticManager.destructive()
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                Image(systemName: ListRowIcon.outline(of: icon))
                    .font(.system(size: DesignTokens.Icon.Spec.listRow.pointSize, weight: DesignTokens.Icon.Spec.listRow.weight))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(StatusTone.error.textColor)
                    .frame(width: iconColumn, height: iconColumn)
                    .accessibilityHidden(true)
                Text(title)
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(StatusTone.error.textColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DesignTokens.Spacing.md)
                if isRunning {
                    ProgressView()
                }
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
    }
}

/// The collapsible one-line explanation at the top of a feature page, as its own card.
struct FeatureHintSection: View {
    let summary: LocalizedStringKey
    var detail: LocalizedStringKey?
    var learnMoreURL: URL?

    var body: some View {
        UnifiedCardGroup {
            FeatureHint(summary: summary, detail: detail, learnMoreURL: learnMoreURL)
                .unifiedCardRow()
        }
    }
}

/// Explanation under one group of a feature settings page: the section footer, never a paragraph
/// inside the card. Same small gray text on every feature page.
struct FeatureFooter: View {
    let text: Text

    init(text: LocalizedStringKey) {
        self.text = Text(text)
    }

    init(verbatim text: String) {
        self.text = Text(verbatim: text)
    }

    var body: some View {
        text
            .font(DesignTokens.Typography.footnote)
            .foregroundStyle(.secondary)
            .lineSpacing(DesignTokens.Typography.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A selectable option row (app icon, lock timeout, account, member role): title, optional
/// subtitle and the shared theme-colored checkmark. One shape for every choice list.
struct SelectionOptionRow: View {
    let title: Text
    var subtitle: Text?
    var systemImage: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.selection()
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                if let systemImage {
                    ListRowIcon(icon: systemImage)
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    title
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let subtitle {
                        subtitle
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: DesignTokens.Spacing.md)
                SelectionCheckmark(isSelected: isSelected)
            }
            .padding(.vertical, DesignTokens.Spacing.xs)
            .frame(minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The inline "nothing here yet" line inside a section: one footnote style everywhere,
/// instead of each page hand-writing its own size and color.
struct InlineEmptyRow: View {
    let text: Text

    init(_ text: LocalizedStringKey) {
        self.text = Text(text)
    }

    init(verbatim text: String) {
        self.text = Text(verbatim: text)
    }

    var body: some View {
        text
            .font(DesignTokens.Typography.footnote)
            .foregroundStyle(.secondary)
            .lineSpacing(DesignTokens.Typography.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, DesignTokens.Spacing.xxs)
    }
}

/// A rule expression (WAF / cache / transform / redirect / snippet) in one monospaced
/// caption style on the standard field surface.
struct RuleExpressionText: View {
    let expression: String

    var body: some View {
        Text(verbatim: expression.withBreakOpportunities)
            .font(DesignTokens.Typography.footnote.monospaced())
            .foregroundStyle(.secondary)
            .lineSpacing(DesignTokens.Typography.lineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, DesignTokens.Spacing.md)
            .background(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(DesignTokens.Opacity.hairlineLight), lineWidth: DesignTokens.Stroke.hairline)
            )
            .textSelection(.enabled)
    }
}

extension View {
    /// The shared "Saving…" overlay for edit sheets: dimmed backdrop and a centered
    /// progress card, identical on every form.
    func savingOverlay(isPresented: Bool) -> some View {
        overlay {
            if isPresented {
                ZStack {
                    Color.black.opacity(DesignTokens.Opacity.muted)
                        .ignoresSafeArea()
                    ProgressView("Saving…")
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                        .padding(.horizontal, DesignTokens.Spacing.xxxl)
                        .padding(.vertical, DesignTokens.Spacing.section)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                                .fill(Color(uiColor: .systemBackground))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous)
                                .strokeBorder(Color.primary.opacity(DesignTokens.Opacity.faint), lineWidth: DesignTokens.Stroke.hairline)
                        )
                        .shadow(color: Color.black.opacity(DesignTokens.Opacity.subtle),
                                radius: DesignTokens.Shadow.cardRadius, x: 0, y: DesignTokens.Shadow.yOffsetFloating)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// First line of a stacked row: plain name and plan badge, no icon. In a dense
/// option list every row carried the same glyph, which read as repetition and
/// squeezed the name.
private struct StackedRowTitle: View {
    let title: LocalizedStringKey
    var badge: PlanBadge?

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Text(title)
                .font(DesignTokens.Typography.body)
                .lineLimit(2)
                .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                .fixedSize(horizontal: false, vertical: true)
            if let badge {
                badge.layoutPriority(1)
            }
        }
    }
}

/// Name on its own line, choices under it. For dense option lists (configuration
/// rules) where a menu row squeezed the setting name out and left a column of
/// identical "Not Set" values with no visible label.
struct StackedChoiceRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    var badge: PlanBadge?
    let selection: Value
    let options: [FeatureOption<Value>]
    var isDisabled = false
    let onChange: (Value) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            StackedRowTitle(title: title, badge: badge)
            Picker(selection: Binding(
                get: { selection },
                set: { newValue in
                    guard newValue != selection else { return }
                    HapticManager.selection()
                    onChange(newValue)
                }
            )) {
                ForEach(options) { option in
                    option.titleText.tag(option.value)
                }
            } label: {
                Text(title)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(isDisabled)
        }
        .unifiedCardRow()
    }
}

/// Menu row without a row icon, for the configuration-rule options whose
/// names repeat down the list: name and badge on the left, current value and
/// the up/down chevron on the right — the same left-label/right-value shape
/// as `DropdownMenuRow`, never a value alone on the left.
struct StackedMenuRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    var badge: PlanBadge?
    let selection: Value
    let options: [FeatureOption<Value>]
    var isDisabled = false
    let onChange: (Value) -> Void

    @Environment(\.themeAccent) private var themeAccent

    private var selectionTitle: Text {
        options.first { $0.value == selection }?.titleText ?? Text(verbatim: "")
    }

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button {
                    guard option.value != selection else { return }
                    HapticManager.selection()
                    onChange(option.value)
                } label: {
                    if option.value == selection {
                        Label { option.titleText } icon: { Image(systemName: AppSymbol.select) }
                    } else {
                        option.titleText
                    }
                }
            }
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                StackedRowTitle(title: title, badge: badge)
                    .layoutPriority(1)
                Spacer(minLength: DesignTokens.Spacing.md)
                selectionTitle
                    .font(DesignTokens.Typography.body)
                    .foregroundStyle(themeAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                Image(systemName: AppSymbol.expandCollapse)
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? DesignTokens.Opacity.disabled : 1)
        .accessibilityLabel(Text(title))
        .accessibilityValue(selectionTitle)
        .unifiedCardRow()
    }
}

/// A rule's matching expression, edited in place: the example is the
/// placeholder, not a prefilled value, and the field grows with the text
/// (one to six lines) instead of reserving a tall blank editor. One shape for
/// the redirect, transform, cache and phase-rule forms.
struct RuleExpressionField: View {
    @Binding var expression: String
    /// Verbatim wirefilter example shown while the field is empty.
    let example: String

    var body: some View {
        TextField(text: $expression, prompt: Text(verbatim: example), axis: .vertical) {
            Text("Matching Expression")
        }
        .lineLimit(1 ... 6)
        .font(DesignTokens.Typography.footnote.monospaced())
        .keyboardType(.asciiCapable)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }
}
