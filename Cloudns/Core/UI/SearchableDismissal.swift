import SwiftUI

// MARK: - Search as a button that expands

/// Search is not core on any page here, so it never sits resident in the
/// navigation bar pushing the content down: a magnifying-glass button in the
/// trailing toolbar expands a field under the bar, Cancel collapses it and
/// clears the query, and leaving the page exits the search state entirely.
///
/// Only long lists (domains, DNS records, logs, user resources that can grow
/// without bound) install this at all; short fixed lists have no search.
/// The field is a plain `TextField` in a safe-area inset rather than
/// `.searchable`: the system drawer's height changes as it collapses during
/// push/pop and large-title transitions, which is what made large-title
/// lists jump and overlap the bar's divider. A button that expands on tap
/// changes height only when the user asks it to.
private struct ExpandableSearchModifier: ViewModifier {
    @Binding var text: String
    let prompt: Text

    @State private var isExpanded = false
    @FocusState private var isFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .stableNavigationBarBackground()
            .safeAreaInset(edge: .top, spacing: DesignTokens.Spacing.none) {
                if isExpanded {
                    searchField
                }
            }
            .toolbar {
                if !isExpanded {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            expand()
                        } label: {
                            Image(systemName: AppSymbol.search)
                        }
                        .accessibilityLabel("Search")
                    }
                }
            }
            .onDisappear {
                // Leaving the page (push, pop or tab switch) exits search:
                // no armed field or stale filter waiting on return.
                isExpanded = false
                isFieldFocused = false
                text = ""
            }
    }

    private var searchField: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.md) {
                Image(systemName: AppSymbol.search)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("", text: $text, prompt: prompt)
                    .focused($isFieldFocused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { isFieldFocused = false }
                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: AppSymbol.clearText)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .frame(minHeight: DesignTokens.Touch.minimum)
            .background(DesignTokens.Colors.card)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))

            Button("Cancel") {
                collapse()
            }
            .frame(minHeight: DesignTokens.Touch.minimum)
        }
        .padding(.horizontal, DesignTokens.Spacing.page)
        .padding(.vertical, DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.page)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }

    private func expand() {
        withAnimation(reduceMotion ? nil : DesignTokens.Motion.standard) {
            isExpanded = true
        }
        DispatchQueue.main.async {
            isFieldFocused = true
        }
    }

    private func collapse() {
        isFieldFocused = false
        text = ""
        withAnimation(reduceMotion ? nil : DesignTokens.Motion.standard) {
            isExpanded = false
        }
    }
}

extension View {
    /// Button-expanded search for long lists; see `ExpandableSearchModifier`.
    func expandableSearch(
        text: Binding<String>,
        prompt: LocalizedStringKey
    ) -> some View {
        modifier(ExpandableSearchModifier(text: text, prompt: Text(prompt)))
    }

    /// Button-expanded search for long lists; see `ExpandableSearchModifier`.
    @_disfavoredOverload
    func expandableSearch(
        text: Binding<String>,
        prompt: Text
    ) -> some View {
        modifier(ExpandableSearchModifier(text: text, prompt: prompt))
    }
}
