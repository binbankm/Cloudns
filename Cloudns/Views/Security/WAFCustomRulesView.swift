import SwiftUI

// MARK: - WAFCustomRulesView

struct WAFCustomRulesView: View {
    let zoneId: String

    @StateObject private var viewModel = WAFViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteConfirm = false

    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.rules.count, limit: CloudflareFeatureCatalog.quota(.wafCustomRules, tier: planStore.tier(for: zoneId)))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchWAFRules(zoneId: zoneId) }) {
            PlanAwareErrorSection(message: (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Custom Rules (\(viewModel.rules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.rules.enumerated()), id: \.element.id) { index, rule in
                            WAFRuleCardView(rule: rule, onEdit: { ruleToEdit = rule }, onToggle: {
                                HapticManager.selection()
                                Task {
                                    if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                        ToastManager.shared.showSuccess(
                                            rule.enabled ? LocalizedStringKey("WAF Rule Disabled") : LocalizedStringKey("WAF Rule Enabled")
                                        )
                                    }
                                }
                            })
                            .ruleRowActions(
                                rule: rule,
                                canMoveUp: viewModel.canMove(rule.id, by: -1),
                                canMoveDown: viewModel.canMove(rule.id, by: 1),
                                onEdit: { ruleToEdit = rule },
                                onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } },
                                onDelete: { ruleToDelete = rule; showingDeleteConfirm = true }
                            )
                            .accessibilityAction(named: Text("Move Up")) {
                                if viewModel.canMove(rule.id, by: -1) {
                                    Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: -1) }
                                }
                            }
                            .accessibilityAction(named: Text("Move Down")) {
                                if viewModel.canMove(rule.id, by: 1) {
                                    Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: 1) }
                                }
                            }
                            .accessibilityAction(named: Text("Delete Rule")) {
                                ruleToDelete = rule
                                showingDeleteConfirm = true
                            }
                            if index < viewModel.rules.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }, footer: {
                    RuleOrderFooter(ruleCount: viewModel.rules.count)
                })
            }
        }
        .navigationTitle("WAF Custom Rules")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading WAF Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No WAF Custom Rules",
                systemImage: AppSymbol.waf,
                description: "Create custom firewall rules to protect your web application from malicious traffic.",
                actionTitle: "Add WAF Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: { Task { await viewModel.fetchWAFRules(zoneId: zoneId) } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    showingAddSheet = true
                }) {
                    Image(systemName: AppSymbol.add)
                }
                .disabled(quota.isFull)
                .accessibilityLabel("Add WAF Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddWAFRuleView(zoneId: zoneId, viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddWAFRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete WAF Rule",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            if let rule = ruleToDelete {
                Button("Delete Rule", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("WAF Rule Deleted")
                        }
                        ruleToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                ruleToDelete = nil
            }
        } message: {
            if let rule = ruleToDelete {
                let ruleName = rule.displayName ?? String(localized: "Untitled Rule")
                Text("Are you sure you want to delete WAF rule '\(ruleName)'?")
            }
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData {
                await viewModel.fetchWAFRules(zoneId: zoneId)
            }
        }
    }
}

// MARK: - WAFRuleCardView

/// WAF / rate-limiting row: shared rule row plus the action badge. No Active/Disabled
/// badge — the switch (and the greyed icon) already say it.
struct WAFRuleCardView: View {
    let rule: WAFRule
    var icon: String = AppSymbol.waf
    var onEdit: (() -> Void)?
    let onToggle: () -> Void

    var body: some View {
        RuleRowView(rule: rule, icon: icon, onEdit: onEdit, onToggle: onToggle) {
            Text(actionDisplayName(rule.action))
                .capsuleBadge(toneForAction(rule.action))
        }
    }

    private func actionDisplayName(_ action: String) -> LocalizedStringKey {
        switch action.lowercased() {
        case "block": return "Block"
        case "managed_challenge": return "Managed Challenge"
        case "js_challenge": return "JS Challenge"
        case "challenge": return "Interactive Challenge"
        case "log": return "Log"
        case "skip": return "Skip"
        default: return LocalizedStringKey(action.capitalized)
        }
    }

    private func toneForAction(_ action: String) -> BadgeTone {
        switch action.lowercased() {
        case "block": return .error
        case "managed_challenge", "js_challenge", "challenge": return .warning
        case "log": return .accent
        case "skip": return .success
        default: return .neutral
        }
    }
}
