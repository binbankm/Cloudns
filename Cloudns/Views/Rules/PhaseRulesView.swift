import SwiftUI

// MARK: - PhaseRulesView

/// List screen shared by Origin, Configuration, Compression and Custom Error rules:
/// enable/disable, edit, reorder (long-press menu), delete with confirmation, plan quota.
struct PhaseRulesView: View {
    let zoneId: String
    let kind: PhaseRuleKind

    @StateObject private var viewModel = RulesetPhaseViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteConfirm = false

    private var tier: PlanTier { planStore.tier(for: zoneId) }

    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.rules.count, limit: CloudflareFeatureCatalog.quota(kind.feature, tier: tier))
    }

    private var isBlocked: Bool { CloudflareFeatureCatalog.isBlocked(kind.feature, tier: tier) }

    var body: some View {
        UnifiedCardPage(onRefresh: { await load() }) {
            // Plan badge always on the page, not only when blocked: a zone
            // that meets the tier sees the same requirement label (green)
            // as one that does not (amber, with the upgrade link).
            UnifiedCardGroup {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    IconListRow(
                        title: Text("Plan"),
                        subtitle: isBlocked
                            ? Text("This feature is not included in the current plan (\(tier.displayName)).")
                            : Text(kind.subtitle),
                        systemImage: kind.icon,
                        isActive: !isBlocked
                    ) {
                        PlanBadge(feature: kind.feature, zoneId: zoneId)
                    }
                    if isBlocked {
                        CloudflareUpgradeLink()
                            .iconColumnTextIndent()
                    }
                }
                .unifiedCardRow()
            }

            if viewModel.hasFetchedData && viewModel.rules.isEmpty && !isBlocked
                && viewModel.errorMessage == nil {
                UnifiedCardGroup {
                    InlineEmptyRow("No Rules").unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add Rule", icon: AppSymbol.add, trailing: { EmptyView() }) {
                        showingAddSheet = true
                    }
                    .disabled(quota.isFull)
                }
            }

            if let errorMessage = (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            if kind == .customErrors {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        NavigationLink {
                            CustomErrorAssetsView(zoneId: zoneId)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                IconListRow("Custom Error Assets", systemImage: AppSymbol.fileText)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("custom-error-assets")
                    }
                } footer: {
                    FeatureFooter(text: "Stored error pages that Custom Error rules can serve by name.")
                }
            }

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: tier)
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Rules (\(viewModel.rules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardRows(items: viewModel.rules) { rule in
                        PhaseRuleRow(rule: rule, kind: kind, onEdit: { ruleToEdit = rule }) {
                            HapticManager.selection()
                            Task {
                                if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                    ToastManager.shared.showSuccess(rule.enabled ? LocalizedStringKey("Rule Disabled") : LocalizedStringKey("Rule Enabled"))
                                }
                            }
                        }
                        .ruleRowActions(
                            rule: rule,
                            canMoveUp: viewModel.canMove(rule.id, by: -1) && !viewModel.isReordering,
                            canMoveDown: viewModel.canMove(rule.id, by: 1) && !viewModel.isReordering,
                            onEdit: { ruleToEdit = rule },
                            onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } },
                            onDelete: { askDelete(rule) }
                        )
                    }
                }, footer: {
                    if viewModel.rules.count > 1 {
                        FeatureFooter(text: "Rules run from top to bottom. Long-press a rule to move it.")
                    }
                })
            }
        }
        .navigationTitle(Text(kind.title))
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            // No full-screen empty state: it would cover the plan badge
            // card above; the empty state is inline instead.
            isEmpty: false,
            empty: EmptyStateConfig(
                title: "No Rules",
                systemImage: kind.icon,
                description: kind.subtitle,
                actionTitle: "Add Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: { Task { await load() } }
        )
        .toolbar {
            if kind == .customErrors {
                // Also reachable when the empty-state overlay covers the list.
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        CustomErrorAssetsView(zoneId: zoneId)
                    } label: {
                        Image(systemName: AppSymbol.fileText)
                    }
                    .accessibilityLabel("Custom Error Assets")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .disabled(quota.isFull || isBlocked)
                .accessibilityLabel("Add Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            PhaseRuleEditorSheet(zoneId: zoneId, kind: kind, viewModel: viewModel, editing: nil)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            PhaseRuleEditorSheet(zoneId: zoneId, kind: kind, viewModel: viewModel, editing: rule)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Rule", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            if let rule = ruleToDelete {
                Button("Delete Rule", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("Rule Deleted")
                        }
                        ruleToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { ruleToDelete = nil }
        } message: {
            if let rule = ruleToDelete {
                Text("Are you sure you want to delete rule '\(PhaseRuleRow.name(of: rule))'?")
            }
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData { await load() }
        }
    }

    private func load() async {
        await viewModel.loadPhase(zoneId: zoneId, phase: kind.phase, cacheKey: "phase_rules_\(zoneId)_\(kind.phase)")
    }

    private func askDelete(_ rule: WAFRule) {
        ruleToDelete = rule
        showingDeleteConfirm = true
    }
}

// MARK: - Kind presentation

extension PhaseRuleKind {
    var title: LocalizedStringKey {
        switch self {
        case .origin: return "Origin Rules"
        case .configuration: return "Configuration Rules"
        case .compression: return "Compression Rules"
        case .customErrors: return "Custom Error Rules"
        }
    }

    var subtitle: LocalizedStringKey {
        switch self {
        case .origin: return "Override destination port, Host header, SNI or DNS record"
        case .configuration: return "Change Cloudflare settings for matching requests"
        case .compression: return "Choose compression algorithms per request"
        case .customErrors: return "Serve your own content for HTTP errors"
        }
    }

    var icon: String {
        switch self {
        case .origin: return AppSymbol.dnsRecords
        case .configuration: return AppSymbol.configuration
        case .compression: return AppSymbol.compression
        case .customErrors: return AppSymbol.customErrors
        }
    }

    var newTitle: LocalizedStringKey {
        switch self {
        case .origin: return "New Origin Rule"
        case .configuration: return "New Configuration Rule"
        case .compression: return "New Compression Rule"
        case .customErrors: return "New Custom Error Rule"
        }
    }

    var editTitle: LocalizedStringKey {
        switch self {
        case .origin: return "Edit Origin Rule"
        case .configuration: return "Edit Configuration Rule"
        case .compression: return "Edit Compression Rule"
        case .customErrors: return "Edit Custom Error Rule"
        }
    }

    /// Placeholder example for a new rule's expression field, not a prefilled value.
    var exampleExpression: String {
        switch self {
        case .customErrors: return "(http.response.code ge 500 and http.response.code le 599)"
        default: return "(http.request.uri.path wildcard \"/*\")"
        }
    }
}

// MARK: - PhaseRuleRow

struct PhaseRuleRow: View {
    let rule: WAFRule
    let kind: PhaseRuleKind
    var onEdit: (() -> Void)?
    let onToggle: () -> Void

    static func name(of rule: WAFRule) -> String {
        rule.displayName ?? String(localized: "Untitled Rule")
    }

    var body: some View {
        RuleRowView(
            rule: rule,
            icon: kind.icon,
            subtitle: summary.isEmpty ? nil : Text(verbatim: summary),
            onEdit: onEdit,
            onToggle: onToggle
        )
    }

    private var summary: String {
        let parameters = PhaseRulePayload.parameters(of: rule)
        switch kind {
        case .origin:
            let draft = OriginRuleDraft(parameters: parameters)
            var parts: [String] = []
            if let port = draft.port { parts.append(String(localized: "Port \(port)")) }
            if !draft.originHost.isEmpty { parts.append(String(localized: "DNS: \(draft.originHost)")) }
            if !draft.hostHeader.isEmpty { parts.append(String(localized: "Host: \(draft.hostHeader)")) }
            if !draft.sniValue.isEmpty { parts.append(String(localized: "SNI: \(draft.sniValue)")) }
            return parts.joined(separator: " · ")
        case .configuration:
            return String(localized: "\(ConfigRuleDraft(parameters: parameters).settingCount) settings")
        case .compression:
            return CompressionRuleDraft(parameters: parameters).algorithmNames.joined(separator: " · ")
        case .customErrors:
            let draft = CustomErrorRuleDraft(parameters: parameters)
            let target = draft.source == .asset ? draft.assetName : draft.contentType
            if let code = draft.code { return "\(code) · \(target)" }
            return target
        }
    }
}
