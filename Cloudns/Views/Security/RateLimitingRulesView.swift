import SwiftUI

// MARK: - RateLimitingRulesView

// Apple HIG Compliant Cloudflare Rate Limiting Rules Engine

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
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                Section(header: Text("Rate Limiting Rules (\(viewModel.rules.count))"), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        WAFRuleCardView(rule: rule, icon: AppSymbol.rateLimit, onToggle: {
                            HapticManager.selection()
                            Task {
                                if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                    ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
                                }
                            }
                        })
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
                                copyToClipboard(rule.expression, toast: "Rule Expression Copied")
                            } label: {
                                Label("Copy Expression", systemImage: AppSymbol.copy)
                            }

                            if let desc = rule.description {
                                Button {
                                    copyToClipboard(desc, toast: "Rule Name Copied")
                                } label: {
                                    Label("Copy Rule Name", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                ruleToDelete = rule
                                showingDeleteConfirm = true
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                ruleToDelete = rule
                                showingDeleteConfirm = true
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
            await viewModel.fetchRateLimitingRules(zoneId: zoneId)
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
        .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
        .sheet(isPresented: $showingAddSheet) {
            AddRateLimitingRuleView(zoneId: zoneId, viewModel: viewModel)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddRateLimitingRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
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
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Untitled Rule")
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
