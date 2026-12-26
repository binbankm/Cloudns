import SwiftUI

// MARK: - Rule list controls

// Shared edit / reorder affordances for ruleset-backed rule lists (WAF custom, rate limiting,
// transform, cache and redirect rules). Order matters: Cloudflare evaluates rules top to bottom.

/// Context menu items: Edit, Move Up, Move Down.
struct RuleOrderMenuItems: View {
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onEdit: () -> Void
    let onMove: (Int) -> Void

    var body: some View {
        Button(action: onEdit) {
            Label("Edit Rule", systemImage: AppSymbol.edit)
        }
        if canMoveUp {
            Button {
                onMove(-1)
            } label: {
                Label("Move Up", systemImage: AppSymbol.moveUp)
            }
        }
        if canMoveDown {
            Button {
                onMove(1)
            } label: {
                Label("Move Down", systemImage: AppSymbol.moveDown)
            }
        }
    }
}

/// Leading swipe action that opens the editor.
struct RuleEditSwipeButton: View {
    @Environment(\.themeAccent) private var themeAccent
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) {
            Label("Edit", systemImage: AppSymbol.edit)
        }
        .tint(themeAccent)
    }
}

/// Footer explaining that order is evaluation order and how to change it.
struct RuleOrderFooter: View {
    let ruleCount: Int

    var body: some View {
        if ruleCount > 1 {
            FeatureFooter(text: "Rules run from top to bottom. Tap Edit to drag rules, or long-press a rule to move it.")
        }
    }
}

extension View {
    /// Adds an `EditButton` (for drag reordering) when there is more than one rule.
    func ruleReorderToolbar(ruleCount: Int, isDisabled: Bool) -> some View {
        toolbar {
            if ruleCount > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                        .disabled(isDisabled)
                }
            }
        }
    }
}
