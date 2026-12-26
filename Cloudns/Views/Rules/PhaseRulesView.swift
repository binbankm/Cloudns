import SwiftUI

// MARK: - PhaseRulesView

/// List screen shared by Origin, Configuration, Compression and Custom Error rules:
/// enable/disable, edit, reorder (drag or menu), delete with confirmation, plan quota.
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
        List {
            if isBlocked {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        IconListRow(
                            title: Text(kind.title),
                            subtitle: Text("This feature is not included in the current plan (\(tier.displayName))."),
                            systemImage: kind.icon,
                            isActive: false
                        ) {
                            PlanBadge(feature: kind.feature, zoneId: zoneId)
                        }
                        CloudflareUpgradeLink()
                            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
                    }
                }
            }

            PlanRestrictionSection(message: viewModel.errorMessage)

            if kind == .customErrors {
                Section(footer: FeatureFooter(text: "Stored error pages that Custom Error rules can serve by name.")) {
                    NavigationLink {
                        CustomErrorAssetsView(zoneId: zoneId)
                    } label: {
                        IconListRow("Custom Error Assets", systemImage: AppSymbol.fileText)
                    }
                    .accessibilityIdentifier("custom-error-assets")
                }
            }

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: tier)
            }

            if !viewModel.rules.isEmpty {
                Section(header: Text("Rules (\(viewModel.rules.count))"), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        PhaseRuleRow(rule: rule, kind: kind) {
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
                            Divider()
                            Button(role: .destructive) {
                                askDelete(rule)
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ConfirmDeleteSwipeButton {
                                askDelete(rule)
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
        .refreshable { await load() }
        .navigationTitle(Text(kind.title))
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty && !isBlocked,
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
        .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
        .sheet(isPresented: $showingAddSheet) {
            PhaseRuleEditorSheet(zoneId: zoneId, kind: kind, viewModel: viewModel, editing: nil)
        }
        .sheet(item: $ruleToEdit) { rule in
            PhaseRuleEditorSheet(zoneId: zoneId, kind: kind, viewModel: viewModel, editing: rule)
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
        HapticManager.impact(.medium)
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

    var defaultExpression: String {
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
    let onToggle: () -> Void

    static func name(of rule: WAFRule) -> String {
        let trimmed = rule.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? String(localized: "Untitled Rule") : trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                IconListRow(
                    title: Text(verbatim: Self.name(of: rule)),
                    subtitle: summary.isEmpty ? nil : Text(verbatim: summary),
                    systemImage: kind.icon,
                    isActive: rule.enabled
                )
                Toggle(isOn: Binding(get: { rule.enabled }, set: { _ in onToggle() })) {}
                    .labelsHidden()
            }
            RuleExpressionText(expression: rule.expression)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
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
