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
