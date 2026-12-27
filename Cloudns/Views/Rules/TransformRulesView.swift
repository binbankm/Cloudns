import SwiftUI

// MARK: - TransformRulesView

struct TransformRulesView: View {
    let zoneId: String

    @StateObject private var viewModel: TransformRulesViewModel
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteAlert = false

    init(zoneId: String) {
        self.zoneId = zoneId
        _viewModel = StateObject(wrappedValue: TransformRulesViewModel(zoneId: zoneId))
    }

    /// Counts enabled rules of the selected type. The docs give "Active Transform Rules" 10/25/50/300
    /// but do not say whether the limit is per type or shared, so the quota is informational only.
    private var quota: QuotaUsage {
        QuotaUsage(
            used: viewModel.rules.filter(\.enabled).count,
            limit: CloudflareFeatureCatalog.quota(.transformRules, tier: planStore.tier(for: zoneId))
        )
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // Outside the list: the empty/error overlay must not trap phase switching.
            Picker("Phase", selection: $viewModel.selectedPhase) {
                Text("Rewrite URL").tag("http_request_transform")
                Text("Request Headers").tag("http_request_late_transform")
                Text("Response Headers").tag("http_response_headers_transform")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.grid)
            .background(DesignTokens.Colors.page)
            contentList
        }
        .navigationTitle("Transform Rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    showingAddSheet = true
                }) {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Transform Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddTransformRuleView(zoneId: zoneId, phase: viewModel.selectedPhase, viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddTransformRuleView(zoneId: zoneId, phase: viewModel.selectedPhase, viewModel: viewModel, editing: rule)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Transform Rule", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
            let ruleName = rule.displayName ?? String(localized: "Untitled Rule")
            Button("Delete '\(ruleName)'", role: .destructive) {
                Task {
                    if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                        ToastManager.shared.showSuccess("Transform Rule Deleted")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { rule in
            let ruleName = rule.displayName ?? String(localized: "Untitled Rule")
            Text("Are you sure you want to delete '\(ruleName)'?")
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData {
                await viewModel.fetchTransformRules()
            }
        }
    }

    @ViewBuilder
    private var contentList: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchTransformRules() }) {
            if let errorMessage = (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(
                    usage: quota,
                    tier: planStore.tier(for: zoneId),
                    enforced: false,
                    note: """
                    Counts enabled rules of this type. Cloudflare does not state whether the limit is per type \
                    or shared; Cloudflare decides when a rule is created.
                    """
                )
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text(phaseSectionHeader), trailing: { EmptyView() }, content: {
                    UnifiedCardRows(items: viewModel.rules) { rule in
                        RuleRowView(
                            rule: rule,
                            icon: AppIcon.transformRules.symbol,
                            onEdit: { ruleToEdit = rule },
                            onToggle: {
                                HapticManager.selection()
                                Task {
                                    if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                        ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
                                    }
                                }
                            }
                        )
                        .ruleRowActions(
                            rule: rule,
                            canMoveUp: viewModel.canMove(rule.id, by: -1) && !viewModel.isReordering,
                            canMoveDown: viewModel.canMove(rule.id, by: 1) && !viewModel.isReordering,
                            onEdit: { ruleToEdit = rule },
                            onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } },
                            onDelete: { ruleToDelete = rule; showingDeleteAlert = true }
                        )
                    }
                }, footer: {
                    if viewModel.rules.count > 1 {
                        FeatureFooter(text: "Rules run from top to bottom. Long-press a rule to move it.")
                    }
                })
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Transform Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No Transform Rules",
                systemImage: AppSymbol.transform,
                description: "Rewrite URL paths, query strings, or modify HTTP headers dynamically at the edge.",
                actionTitle: "Add Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: { Task { await viewModel.fetchTransformRules() } }
        )
    }

    /// The segmented control above already names the type, so the section
    /// header only carries the count.
    private var phaseSectionHeader: LocalizedStringKey {
        "Rules (\(viewModel.rules.count))"
    }
}
