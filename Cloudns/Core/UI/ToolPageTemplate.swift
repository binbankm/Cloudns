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
        HStack(spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: systemImage)
            TextField(text: $text, prompt: Text(prompt).foregroundColor(.secondary)) { EmptyView() }
                .foregroundStyle(.primary)
                .tint(.primary)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(DesignTokens.Typography.body.monospacedDigit())
                .focused(focus)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: AppSymbol.clearText)
                        .foregroundStyle(.secondary)
                        .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear Input"))
            }
        }
        .frame(minHeight: DesignTokens.Touch.minimum)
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
            HStack(spacing: DesignTokens.Spacing.md) {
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
            .padding(.vertical, DesignTokens.Spacing.xxs)
            .padding(.horizontal, DesignTokens.Spacing.xxs)
        }
        .scrollIndicators(.visible)
    }
}

private struct ToolPresetChipLabel: View {
    let text: String
    let isSelected: Bool
    @Environment(\.themeAccent) private var accent
    @Environment(\.themeOnAccent) private var onAccent

    var body: some View {
        Group {
            if isSelected {
                chip.foregroundStyle(onAccent).background(accent).clipShape(Capsule())
            } else {
                chip.badgeColors(.accent).clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(accent.opacity(DesignTokens.Opacity.subtle), lineWidth: DesignTokens.Stroke.hairline))
            }
        }
        .frame(minHeight: DesignTokens.Touch.minimum)
        .contentShape(Rectangle())
    }

    private var chip: some View {
        Text(verbatim: text)
            .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium).monospacedDigit())
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.vertical, DesignTokens.Spacing.md)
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
    /// Why the button is disabled, shown under it so a gray button never looks broken.
    var disabledHint: LocalizedStringKey?
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            runButton
            if isDisabled, let disabledHint {
                Label(disabledHint, systemImage: AppSymbol.info)
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(DesignTokens.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Same row box as every card row, so the button lines up with the
        // query field above it inside the input card.
        .unifiedCardRow()
    }

    private var runButton: some View {
        Button {
            HapticManager.impact(.light)
            action()
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                if isRunning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                        .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                        .accessibilityHidden(true)
                }
                Text(isRunning ? (runningTitle ?? title) : title)
                    .font(DesignTokens.Typography.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.actionButtonLabelMinHeight)
            .contentShape(Rectangle())
        }
        .accentProminentButton()
        .disabled(isDisabled || isRunning)
    }
}

/// Error from the last run, in the fixed error color; the raw Cloudflare/server text is folded
/// under "Details" by `ErrorMessageText`.
struct ToolErrorSection: View {
    let message: String

    var body: some View {
        UnifiedCardSection(title: "Error") {
            UnifiedCardGroup {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                    Image(systemName: AppSymbol.warning)
                        .font(DesignTokens.Typography.statusFont)
                        .foregroundStyle(StatusTone.error.textColor)
                        .accessibilityHidden(true)
                    ErrorMessageText(message, alignment: .leading)
                }
                .unifiedCardRow()
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Shown under the input card before the first run: a plain footnote line (no card), in the
/// feature-page template shape, so the page never looks empty or broken.
struct ToolEmptyHint: View {
    let text: LocalizedStringKey
    var systemImage: String = AppSymbol.info

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
            Image(systemName: systemImage)
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            SectionFootnote(text: text)
        }
        .padding(.horizontal, DesignTokens.Spacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Inline loading row inside a result section.
struct ToolLoadingRow: View {
    let message: LocalizedStringKey

    var body: some View {
        HStack {
            Spacer()
            ProgressView(message)
                .font(DesignTokens.Typography.subheadline)
                .padding(.vertical, DesignTokens.Spacing.lg)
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
        HStack(spacing: DesignTokens.Spacing.iconText) {
            if let systemImage {
                ListRowIcon(icon: systemImage, style: .inline)
            }
            Text(verbatim: value.withBreakOpportunities)
                .font(DesignTokens.Typography.callout.monospacedDigit())
                .foregroundStyle(.primary)
                .lineSpacing(DesignTokens.Typography.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: DesignTokens.Spacing.md)
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.tint)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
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
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.sm) {
            Image(systemName: tone.symbol)
                .foregroundStyle(tone.textColor)
                .accessibilityHidden(true)
            text
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                .foregroundStyle(tone.textColor)
                .lineSpacing(DesignTokens.Typography.lineSpacing)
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
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
            label
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignTokens.Spacing.md)
            Text(verbatim: value.withBreakOpportunities)
                .font(DesignTokens.Typography.callout.monospacedDigit())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Button {
                copyToClipboard(value, toast: toast)
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.tint)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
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
