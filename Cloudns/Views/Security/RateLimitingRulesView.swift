import SwiftUI

// MARK: - RateLimitingRulesView

struct RateLimitingRulesView: View {
    let zoneId: String

    @StateObject private var viewModel = RateLimitingViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteConfirm = false

    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.rules.count, limit: CloudflareFeatureCatalog.quota(.rateLimitingRules, tier: planStore.tier(for: zoneId)))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchRateLimitingRules(zoneId: zoneId) }) {
            PlanAwareErrorSection(message: (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Rate Limiting Rules (\(viewModel.rules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.rules.enumerated()), id: \.element.id) { index, rule in
                            WAFRuleCardView(rule: rule, icon: AppSymbol.rateLimit, onEdit: { ruleToEdit = rule }, onToggle: {
                                HapticManager.selection()
                                Task {
                                    if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                        ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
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
        .navigationTitle("Rate Limiting")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Rate Limiting Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No Rate Limiting Rules",
                systemImage: AppSymbol.rateLimit,
                description: """
                You haven't created any rate limiting rules yet. \
                Add a rule to protect your site from brute force attacks.
                """,
                actionTitle: "Add Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: { Task { await viewModel.fetchRateLimitingRules(zoneId: zoneId) } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    HapticManager.impact(.light)
                    showingAddSheet = true
                }) {
                    Image(systemName: AppSymbol.add)
                }
                .disabled(quota.isFull)
                .accessibilityLabel("Add Rate Limiting Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddRateLimitingRuleView(zoneId: zoneId, viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddRateLimitingRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Rate Limiting Rule",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            if let rule = ruleToDelete {
                Button("Delete Rule", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("Rate Limiting Rule Deleted")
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
                Text("Are you sure you want to delete rate limiting rule '\(ruleName)'?")
            }
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData {
                await viewModel.fetchRateLimitingRules(zoneId: zoneId)
            }
        }
    }
}
