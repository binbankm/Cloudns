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

/// Menu item that opens the editor (card rows have no swipe actions).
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
            FeatureFooter(text: "Rules run from top to bottom. Long-press a rule to move it.")
        }
    }
}

extension View {
    /// Legacy no-op: drag reordering needed a list `EditButton`; on a card
    /// page rules move through the long-press menu (`RuleOrderMenuItems`),
    /// so there is no edit mode to toggle. Kept so existing call sites keep
    /// compiling while pages move over; new code should not add it.
    func ruleReorderToolbar(ruleCount: Int, isDisabled: Bool) -> some View {
        self
    }
}
