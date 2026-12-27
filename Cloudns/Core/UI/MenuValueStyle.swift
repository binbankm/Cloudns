import SwiftUI

// MARK: - Menu value colors

//
// One rule for every value shown at the trailing edge of a row:
// a value the user can change (a menu picker's current choice) uses the theme color,
// so it reads as tappable; a value that is only displayed (read-only rows, link-row
// summaries, "Unknown") stays secondary gray, so it never looks like a control.
// Status colors are the exception and keep their fixed meaning.

private struct SelectableMenuValueModifier: ViewModifier {
    @Environment(\.themeAccent) private var themeAccent

    func body(content: Content) -> some View {
        content.tint(themeAccent)
    }
}

extension View {
    /// Colors a menu picker's current value with the theme accent: the value can be changed.
    /// Apply to the `Picker` itself; the label keeps its normal colors.
    func selectableMenuValue() -> some View {
        modifier(SelectableMenuValueModifier())
    }

    /// Colors a read-only displayed value secondary gray: it is shown, not chosen.
    func displayValue() -> some View {
        foregroundStyle(.secondary)
    }
}

/// The one dropdown row for the whole app: outline icon and name on the left,
/// current value and the up/down chevron on the right. A system menu picker
/// squeezed the name when the value was long and rendered inconsistently
/// inside cards; this row keeps the name at full width and shrinks the value.
struct DropdownMenuRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    let icon: String
    var subtitle: Text?
    var badge: PlanBadge?
    var identifier: String?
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
                FeatureRowLabel(title: title, icon: icon, subtitle: subtitle, badge: badge, identifier: identifier)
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(Text(title))
        .accessibilityValue(selectionTitle)
    }
}
