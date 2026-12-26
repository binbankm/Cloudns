import SwiftUI

// MARK: - CacheRulesView

// Apple HIG Compliant Cloudflare Cache Rules & Edge TTL Engine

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
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                Section(header: Text("Configured Cache Rules (\(viewModel.rules.count))"), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        CacheRuleCardView(rule: rule) {
                            HapticManager.selection()
                            Task {
                                if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                    ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { ruleToEdit = rule }
                        .contextMenu {
                            RuleOrderMenuItems(
                                canMoveUp: viewModel.canMove(rule.id, by: -1),
                                canMoveDown: viewModel.canMove(rule.id, by: 1),
                                onEdit: { ruleToEdit = rule },
                                onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } }
                            )

                            Divider()

                            Button {
                                copyToClipboard(rule.expression, toast: "Expression Copied")
                            } label: {
                                Label("Copy Expression", systemImage: AppSymbol.copy)
                            }

                            if let desc = rule.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    copyToClipboard(desc, toast: "Rule Name Copied")
                                } label: {
                                    Label("Copy Rule Name", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                ruleToDelete = rule
                                showingDeleteConfirm = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                ruleToDelete = rule
                                showingDeleteConfirm = true
                                HapticManager.impact(.medium)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            RuleEditSwipeButton { ruleToEdit = rule }
                        }
                    }
                    .onMove { source, destination in
                        Task { await viewModel.moveRules(zoneId: zoneId, from: source, to: destination) }
                    }
                    .moveDisabled(viewModel.isReordering)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await viewModel.fetchCacheRules()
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
        .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
        .sheet(isPresented: $showingAddSheet) {
            AddCacheRuleView(zoneId: zoneId, viewModel: viewModel)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddCacheRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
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
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Untitled Rule")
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

// MARK: - CacheRuleCardView (Inlined & Cohesive)

struct CacheRuleCardView: View {
    let rule: WAFRule
    let onToggle: () -> Void

    private var titleText: Text {
        if let desc = rule.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Text(verbatim: desc)
        }
        return Text("Unnamed Rule")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                IconListRow(
                    title: titleText,
                    systemImage: AppIcon.cacheRules.symbol,
                    isActive: rule.enabled
                ) {
                    if let cache = rule.action_parameters?.cache {
                        Text(cache ? LocalizedStringKey("Eligible for cache") : LocalizedStringKey("Bypass Cache"))
                            .capsuleBadge(cache ? .accent : .warning)
                    }
                }
                Toggle(isOn: Binding(
                    get: { rule.enabled },
                    set: { _ in onToggle() }
                )) {}
                    .labelsHidden()
            }

            RuleExpressionText(expression: rule.expression)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
    }
}
