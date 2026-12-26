import SwiftUI
import UIKit

// MARK: - Tool page template

//
// Every diagnostics tool page has the same shape: an input card at the top (query field,
// optional presets and options, one theme-filled primary button), then result sections, and a
// short guidance row while there is nothing to show yet. The pieces below draw that shape so the
// ten tools, DNS export and the Workers AI playground look and behave the same.

/// The query field of a tool's input card: theme-colored outline icon, monospaced input and a
/// clear button once something is typed.
struct ToolQueryField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    var systemImage: String = AppSymbol.search
    var keyboard: UIKeyboardType = .URL
    var focus: FocusState<Bool>.Binding
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            ListRowIcon(icon: systemImage)
            TextField(prompt, text: $text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospacedDigit())
                .focused(focus)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: AppSymbol.clearText)
                        .foregroundStyle(.secondary)
                        .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear Input"))
            }
        }
    }
}

/// Example inputs under the query field; tapping one fills the field and runs the tool. The chip
/// matching the current input is drawn filled.
struct ToolPresetChips: View {
    let presets: [String]
    var selected: String?
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { preset in
                    Button {
                        HapticManager.selection()
                        onSelect(preset)
                    } label: {
                        ToolPresetChipLabel(text: preset, isSelected: preset == selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(preset == selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }
}

private struct ToolPresetChipLabel: View {
    let text: String
    let isSelected: Bool
    @Environment(\.themeAccent) private var accent
    @Environment(\.themeOnAccent) private var onAccent

    var body: some View {
        if isSelected {
            chip.foregroundStyle(onAccent).background(accent).clipShape(Capsule())
        } else {
            chip.badgeColors(.accent).clipShape(Capsule())
        }
    }

    private var chip: some View {
        Text(verbatim: text)
            .font(.caption.weight(.medium).monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Capsule())
    }
}

/// The one primary action of a tool page: full width, filled with the theme color, with a spinner
/// and a "running" title while the query is in flight.
struct ToolRunButton: View {
    let title: LocalizedStringKey
    /// Title while running; instant tools (no network) leave it `nil`.
    var runningTitle: LocalizedStringKey?
    let systemImage: String
    var isRunning = false
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.impact(.light)
            action()
        } label: {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
                Text(isRunning ? (runningTitle ?? title) : title)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget - 8)
        }
        .accentProminentButton()
        .disabled(isDisabled || isRunning)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }
}

/// Error from the last run, in the fixed error color; the raw Cloudflare/server text is folded
/// under "Details" by `ErrorMessageText`.
struct ToolErrorSection: View {
    let message: String

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: LayoutSpacing.iconText) {
                Image(systemName: AppSymbol.warning)
                    .font(IconStyle.statusFont)
                    .foregroundStyle(StatusTone.error.textColor)
                    .accessibilityHidden(true)
                ErrorMessageText(message, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
        } header: {
            Text("Error")
        }
    }
}

/// Shown under the input card before the first run: a plain footnote line (no card), in the
/// feature-page template shape, so the page never looks empty or broken.
struct ToolEmptyHint: View {
    let text: LocalizedStringKey
    var systemImage: String = AppSymbol.info

    var body: some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: systemImage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                SectionFootnote(text: text)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
            .accessibilityElement(children: .combine)
        }
    }
}

/// Inline loading row inside a result section.
struct ToolLoadingRow: View {
    let message: LocalizedStringKey

    var body: some View {
        HStack {
            Spacer()
            ProgressView(message)
                .padding(.vertical, 8)
            Spacer()
        }
    }
}

/// A technical result value (IP, hostname, CIDR) with a copy button and long-press copy.
struct ToolCopyValueRow: View {
    let value: String
    var systemImage: String?
    let toast: LocalizedStringKey
    var copyMenuTitle: LocalizedStringKey = "Copy"

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            if let systemImage {
                ListRowIcon(icon: systemImage, style: .inline)
            }
            Text(verbatim: value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: LayoutSpacing.minTapTarget, minHeight: LayoutSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Copy"))
        }
        .contextMenu {
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Label(copyMenuTitle, systemImage: AppSymbol.copy)
            }
        }
    }
}

/// A one-line verdict inside a tool's input card (matched / not matched / invalid), with the
/// status glyph so the meaning never depends on color alone.
struct ToolStatusLine: View {
    let tone: StatusTone
    let text: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: tone.symbol)
                .foregroundStyle(tone.textColor)
                .accessibilityHidden(true)
            text
                .font(.subheadline)
                .foregroundStyle(tone.textColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A labeled technical result ("Ray ID — 8f…") with the standard copy button: the key/value
/// shape of the trace, dig and header tools, drawn once here instead of per tool.
struct ToolKeyValueRow: View {
    let label: Text
    let value: String
    let toast: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: LayoutSpacing.iconText) {
            label
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(verbatim: value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: LayoutSpacing.minTapTarget, minHeight: LayoutSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Copy"))
        }
        .contextMenu {
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Label("Copy", systemImage: AppSymbol.copy)
            }
        }
    }
}
