import SwiftUI

// MARK: - Rule row scaffold

/// One row layout for every ruleset-backed rule list (WAF custom, rate limiting, cache,
/// redirect, transform, phase and snippet trigger rules): icon + name + badge, an enable
/// switch, optional detail lines and the matching expression, indented to the text column.
///
/// The name/detail area is a real `Button` and the switch sits outside it, so tapping the
/// switch can never also open the editor (an ancestor `onTapGesture` competed with the
/// toggle), VoiceOver gets two distinct controls, and both keep a ≥44 pt touch target.
struct RuleRowView<Badge: View, Detail: View>: View {
    let rule: WAFRule
    let icon: String
    var subtitle: Text?
    /// `nil` hides the expression (e.g. a trigger rule that matches everything).
    var showsExpression = true
    var onEdit: (() -> Void)?
    var onToggle: (() -> Void)?
    @ViewBuilder var badge: () -> Badge
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                editArea {
                    IconListRow(
                        title: rule.displayName.map { Text(verbatim: $0) } ?? Text("Untitled Rule"),
                        subtitle: subtitle,
                        systemImage: icon,
                        isActive: rule.enabled
                    ) {
                        badge()
                    }
                }
                if let onToggle {
                    Toggle(isOn: Binding(get: { rule.enabled }, set: { _ in onToggle() })) {}
                        .labelsHidden()
                        .accessibilityLabel(rule.displayName.map { Text(verbatim: $0) } ?? Text("Untitled Rule"))
                }
            }
            editArea {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                    detail()
                    if showsExpression {
                        RuleExpressionText(expression: rule.expression)
                            .lineLimit(3)
                    }
                }
                .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            }
        }
        .unifiedCardRow()
    }

    /// Wraps content in the edit button when the row is editable; plain content otherwise.
    @ViewBuilder
    private func editArea<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if let onEdit {
            Button(action: onEdit) { content() }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Edit Rule"))
        } else {
            content()
        }
    }
}

extension RuleRowView where Badge == EmptyView, Detail == EmptyView {
    init(
        rule: WAFRule,
        icon: String,
        subtitle: Text? = nil,
        showsExpression: Bool = true,
        onEdit: (() -> Void)? = nil,
        onToggle: (() -> Void)? = nil
    ) {
        self.init(
            rule: rule, icon: icon, subtitle: subtitle, showsExpression: showsExpression,
            onEdit: onEdit, onToggle: onToggle, badge: { EmptyView() }, detail: { EmptyView() }
        )
    }
}

extension RuleRowView where Detail == EmptyView {
    init(
        rule: WAFRule,
        icon: String,
        subtitle: Text? = nil,
        showsExpression: Bool = true,
        onEdit: (() -> Void)? = nil,
        onToggle: (() -> Void)? = nil,
        @ViewBuilder badge: @escaping () -> Badge
    ) {
        self.init(
            rule: rule, icon: icon, subtitle: subtitle, showsExpression: showsExpression,
            onEdit: onEdit, onToggle: onToggle, badge: badge, detail: { EmptyView() }
        )
    }
}

// MARK: - Row actions

/// Context menu + accessibility actions shared by the reorderable rule lists, in one order
/// everywhere: Edit / Move, page-specific copies, Copy Expression, Copy Rule Name, Delete.
/// Card pages have no swipe actions, so the same actions are exposed to VoiceOver.
private struct RuleRowActionsModifier<ExtraMenu: View>: ViewModifier {
    let rule: WAFRule
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onEdit: () -> Void
    let onMove: (Int) -> Void
    let onDelete: () -> Void
    @ViewBuilder let extraMenu: () -> ExtraMenu

    func body(content: Content) -> some View {
        content
            .contextMenu {
                RuleOrderMenuItems(
                    canMoveUp: canMoveUp,
                    canMoveDown: canMoveDown,
                    onEdit: onEdit,
                    onMove: onMove
                )
                Divider()
                extraMenu()
                Button {
                    copyToClipboard(rule.expression, toast: "Expression Copied")
                } label: {
                    Label("Copy Expression", systemImage: AppSymbol.copy)
                }
                if let name = rule.displayName {
                    Button {
                        copyToClipboard(name, toast: "Rule Name Copied")
                    } label: {
                        Label("Copy Rule Name", systemImage: AppSymbol.copy)
                    }
                }
                Divider()
                Button(role: .destructive) {
                    HapticManager.impact(.medium)
                    onDelete()
                } label: {
                    Label("Delete Rule", systemImage: AppSymbol.delete)
                }
            }
            .accessibilityActions {
                Button("Edit Rule", action: onEdit)
                if canMoveUp {
                    Button("Move Up") { onMove(-1) }
                }
                if canMoveDown {
                    Button("Move Down") { onMove(1) }
                }
                Button("Delete Rule", role: .destructive) {
                    HapticManager.impact(.medium)
                    onDelete()
                }
            }
    }
}

extension View {
    func ruleRowActions<ExtraMenu: View>(
        rule: WAFRule,
        canMoveUp: Bool,
        canMoveDown: Bool,
        onEdit: @escaping () -> Void,
        onMove: @escaping (Int) -> Void,
        onDelete: @escaping () -> Void,
        @ViewBuilder extraMenu: @escaping () -> ExtraMenu
    ) -> some View {
        modifier(RuleRowActionsModifier(
            rule: rule, canMoveUp: canMoveUp, canMoveDown: canMoveDown,
            onEdit: onEdit, onMove: onMove, onDelete: onDelete, extraMenu: extraMenu
        ))
    }

    func ruleRowActions(
        rule: WAFRule,
        canMoveUp: Bool,
        canMoveDown: Bool,
        onEdit: @escaping () -> Void,
        onMove: @escaping (Int) -> Void,
        onDelete: @escaping () -> Void
    ) -> some View {
        ruleRowActions(
            rule: rule, canMoveUp: canMoveUp, canMoveDown: canMoveDown,
            onEdit: onEdit, onMove: onMove, onDelete: onDelete, extraMenu: { EmptyView() }
        )
    }
}
