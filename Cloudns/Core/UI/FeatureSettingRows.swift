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
        HStack(spacing: LayoutSpacing.iconText) {
            ListRowIcon(icon: icon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .foregroundStyle(.primary)
                    if let badge {
                        badge
                    }
                }
                if let subtitle {
                    subtitle
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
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
                .disabled(!isReady)
            }
        }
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
        badge: PlanBadge? = nil,
        viewModel: BaseLoadableViewModel,
        onToast: LocalizedStringKey,
        offToast: LocalizedStringKey,
        write: @escaping (Bool) async -> Void
    ) {
        self.init(
            title: title, icon: icon, settingId: settingId, zoneId: zoneId,
            isOn: isOn, isReady: isReady, badge: badge
        ) { newValue in
            viewModel.runWrite(successToast: newValue ? onToast : offToast) { await write(newValue) }
        }
    }
}

/// One choice in a `FeaturePickerRow`.
struct FeatureOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: LocalizedStringKey

    var id: Value { value }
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
    var identifier: String?
    let onChange: (Value) -> Void

    @ObservedObject private var reads = ZoneSettingReadStatus.shared

    var body: some View {
        Group {
            if let settingId, reads.didFail(settingId, zoneId: zoneId) {
                FeatureUnknownRow(title: title, icon: icon, subtitle: subtitle, identifier: identifier)
            } else {
                Picker(selection: Binding(
                    get: { selection },
                    set: { newValue in
                        guard isReady, newValue != selection else { return }
                        HapticManager.selection()
                        onChange(newValue)
                    }
                )) {
                    ForEach(options) { option in
                        Text(option.title).tag(option.value)
                    }
                } label: {
                    FeatureRowLabel(title: title, icon: icon, subtitle: subtitle, identifier: identifier)
                }
                .pickerStyle(.menu)
                .selectableMenuValue()
                .disabled(!isReady)
            }
        }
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
            LabeledContent {
                if let value {
                    value
                        .displayValue()
                }
            } label: {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
            }
        }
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
            LabeledContent {
                trailing()
            } label: {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
            }
        }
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
            LabeledContent {
                trailing()
            } label: {
                FeatureRowLabel(title: title, icon: icon, identifier: identifier)
            }
            .contentShape(Rectangle())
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
            HStack {
                FeatureRowLabel(title: title, icon: icon)
                Spacer()
                Image(systemName: AppSymbol.externalLink)
                    .font(.footnote.weight(.semibold))
                    .subtleForeground()
                    .accessibilityHidden(true)
            }
        }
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

    @ScaledMetric(relativeTo: .body) private var iconColumn = IconSpec.listRow.columnWidth

    var body: some View {
        Button {
            HapticManager.destructive()
            action()
        } label: {
            HStack(spacing: LayoutSpacing.iconText) {
                Image(systemName: ListRowIcon.outline(of: icon))
                    .foregroundStyle(StatusTone.error.textColor)
                    .frame(width: iconColumn)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(StatusTone.error.textColor)
                Spacer()
                if isRunning {
                    ProgressView()
                }
            }
            // List rows already guarantee the 44 pt tap height; an extra min height made this row taller.
            .contentShape(Rectangle())
        }
        .disabled(isRunning)
    }
}

/// The collapsible one-line explanation at the top of a feature page, as its own card.
struct FeatureHintSection: View {
    let summary: LocalizedStringKey
    var detail: LocalizedStringKey?
    var learnMoreURL: URL?

    var body: some View {
        Section {
            FeatureHint(summary: summary, detail: detail, learnMoreURL: learnMoreURL)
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
            .font(.footnote)
            .foregroundStyle(.secondary)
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
            HStack(spacing: LayoutSpacing.iconText) {
                if let systemImage {
                    ListRowIcon(icon: systemImage)
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let subtitle {
                        subtitle
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                SelectionCheckmark(isSelected: isSelected)
            }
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
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A rule expression (WAF / cache / transform / redirect / snippet) in one monospaced
/// caption style on the standard field surface.
struct RuleExpressionText: View {
    let expression: String

    var body: some View {
        Text(verbatim: expression)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: CardStyle.fieldCornerRadius, style: .continuous)
                    .fill(Color(uiColor: .tertiarySystemFill))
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
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                    ProgressView("Saving…")
                        .padding(24)
                        .background(
                            RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
                                .fill(Color(uiColor: .systemBackground))
                        )
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
