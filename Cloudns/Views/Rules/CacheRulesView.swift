import SwiftUI

// MARK: - CacheRulesView

struct CacheRulesView: View {
    let zoneId: String

    @StateObject private var viewModel: CacheRulesViewModel
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteConfirm = false

    init(zoneId: String) {
        self.zoneId = zoneId
        _viewModel = StateObject(wrappedValue: CacheRulesViewModel(zoneId: zoneId))
    }

    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.rules.count, limit: CloudflareFeatureCatalog.quota(.cacheRules, tier: planStore.tier(for: zoneId)))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchCacheRules() }) {
            if let errorMessage = (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Configured Cache Rules (\(viewModel.rules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardRows(items: viewModel.rules) { rule in
                        RuleRowView(
                            rule: rule,
                            icon: AppIcon.cacheRules.symbol,
                            onEdit: { ruleToEdit = rule },
                            onToggle: {
                                HapticManager.selection()
                                Task {
                                    if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                        ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
                                    }
                                }
                            }
                        ) {
                            if let cache = rule.action_parameters?.cache {
                                Text(cache ? LocalizedStringKey("Eligible for cache") : LocalizedStringKey("Bypass Cache"))
                                    .capsuleBadge(cache ? .accent : .warning)
                            }
                        }
                        .ruleRowActions(
                            rule: rule,
                            canMoveUp: viewModel.canMove(rule.id, by: -1) && !viewModel.isReordering,
                            canMoveDown: viewModel.canMove(rule.id, by: 1) && !viewModel.isReordering,
                            onEdit: { ruleToEdit = rule },
                            onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } },
                            onDelete: { ruleToDelete = rule; showingDeleteConfirm = true }
                        )
                    }
                }, footer: {
                    if viewModel.rules.count > 1 {
                        FeatureFooter(text: "Rules run from top to bottom. Long-press a rule to move it.")
                    }
                })
            }
        }
        .navigationTitle("Cache Rules")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Cache Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No Cache Rules",
                systemImage: AppSymbol.cacheRules,
                description: "You haven't created any custom cache rules yet.",
                actionTitle: "Add Cache Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: { Task { await viewModel.fetchCacheRules() } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    showingAddSheet = true
                }) {
                    Image(systemName: AppSymbol.add)
                }
                .disabled(quota.isFull)
                .accessibilityLabel("Add Cache Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddCacheRuleView(zoneId: zoneId, viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddCacheRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Cache Rule",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            if let rule = ruleToDelete {
                Button("Delete Rule", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("Cache Rule Deleted")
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
                Text("Are you sure you want to delete cache rule '\(ruleName)'?")
            }
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData {
                await viewModel.fetchCacheRules()
            }
        }
    }
}
