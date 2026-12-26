import SwiftUI

// MARK: - TransformRulesView

// Apple HIG Compliant Cloudflare Transform Rules (URL Rewrite & Header Manipulation)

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
        contentList
            .navigationTitle("Transform Rules")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.fetchTransformRules()
            }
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
            .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
            .sheet(isPresented: $showingAddSheet) {
                AddTransformRuleView(zoneId: zoneId, initialPhase: viewModel.selectedPhase, viewModel: viewModel)
            }
            .sheet(item: $ruleToEdit) { rule in
                AddTransformRuleView(zoneId: zoneId, initialPhase: viewModel.selectedPhase, viewModel: viewModel, editing: rule)
            }
            .confirmationDialog("Delete Transform Rule", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Untitled Rule")
                Button("Delete '\(ruleName)'", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("Transform Rule Deleted")
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { rule in
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Untitled Rule")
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
        List {
            Section {
                Picker("Phase", selection: $viewModel.selectedPhase) {
                    Text("Rewrite URL").tag("http_request_transform")
                    Text("Request Headers").tag("http_request_late_transform")
                    Text("Response Headers").tag("http_response_headers_transform")
                }
                .pickerStyle(.segmented)
            }

            PlanRestrictionSection(message: viewModel.errorMessage)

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
                Section(header: Text(phaseSectionHeader), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        TransformRuleCardView(rule: rule) {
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

                            if let desc = rule.description {
                                Button {
                                    copyToClipboard(desc, toast: "Rule Name Copied")
                                } label: {
                                    Label("Copy Rule Name", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                ruleToDelete = rule
                                showingDeleteAlert = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                ruleToDelete = rule
                                showingDeleteAlert = true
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

    private var phaseSectionHeader: LocalizedStringKey {
        switch viewModel.selectedPhase {
        case "http_request_transform":
            return "URL Rewrite Rules (\(viewModel.rules.count))"
        case "http_request_late_transform":
            return "Request Header Rules (\(viewModel.rules.count))"
        case "http_response_headers_transform":
            return "Response Header Rules (\(viewModel.rules.count))"
        default:
            return "Transform Rules (\(viewModel.rules.count))"
        }
    }
}

// MARK: - TransformRuleCardView (Inlined & Cohesive)

struct TransformRuleCardView: View {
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
                    systemImage: AppIcon.transformRules.symbol,
                    isActive: rule.enabled
                )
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
