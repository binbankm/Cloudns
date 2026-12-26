import SwiftUI

// MARK: - WAFCustomRulesView

// Apple HIG Compliant Cloudflare Web Application Firewall Custom Rule Engine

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
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                Section(header: Text("Custom Rules (\(viewModel.rules.count))"), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        WAFRuleCardView(rule: rule, onToggle: {
                            HapticManager.selection()
                            Task {
                                if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                    ToastManager.shared.showSuccess(
                                        rule.enabled ? LocalizedStringKey("WAF Rule Disabled") : LocalizedStringKey("WAF Rule Enabled")
                                    )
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
            await viewModel.fetchWAFRules(zoneId: zoneId)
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
        .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
        .sheet(isPresented: $showingAddSheet) {
            AddWAFRuleView(zoneId: zoneId, viewModel: viewModel)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddWAFRuleView(zoneId: zoneId, viewModel: viewModel, editing: rule)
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
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Untitled Rule")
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

struct WAFRuleCardView: View {
    let rule: WAFRule
    var icon: String = AppSymbol.waf
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                IconListRow(
                    title: titleText,
                    systemImage: icon,
                    isActive: rule.enabled
                ) {
                    Text(actionDisplayName(rule.action))
                        .capsuleBadge(toneForAction(rule.action))
                    Text(rule.enabled ? LocalizedStringKey("Active") : LocalizedStringKey("Disabled"))
                        .capsuleBadge(rule.enabled ? .success : .neutral)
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

    private var titleText: Text {
        if let desc = rule.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Text(verbatim: desc)
        }
        return Text("Untitled Rule")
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
