import SwiftUI

// MARK: - ManagedWAFRulesView

// Deployed WAF managed rulesets: on/off and ruleset-level overrides (action, status).

struct ManagedWAFRulesView: View {
    let zoneId: String

    @StateObject private var viewModel = ManagedWAFViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var ruleToEdit: WAFRule?

    private var tier: PlanTier { planStore.tier(for: zoneId) }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetch(zoneId: zoneId) }) {
            PlanAwareErrorSection(message: (viewModel.executeRules.isEmpty) ? nil : viewModel.errorMessage)

            UnifiedCardSection {
                UnifiedCardGroup {
                    planRow(title: "Cloudflare Free Managed Ruleset", feature: .wafFreeManagedRuleset)
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    planRow(title: "Cloudflare Managed Ruleset", feature: .wafManagedRuleset)
                        .unifiedCardRow()
                }
            } footer: {
                if tier == .free {
                    FeatureFooter(text: "On the Free plan Cloudflare deploys the Free Managed Ruleset by default; it may not appear in the list below.")
                } else if !tier.isKnown {
                    // Conditional wording: the plan is unknown, so the footer
                    // must not claim this zone is on the Free plan.
                    FeatureFooter(text: "On Free plans Cloudflare deploys the Free Managed Ruleset by default; it may not appear in the list below.")
                }
            }

            if viewModel.hasFetchedData && viewModel.executeRules.isEmpty && viewModel.errorMessage == nil {
                UnifiedCardGroup {
                    InlineEmptyRow("No Managed Rulesets")
                        .unifiedCardRow()
                }
            }

            if !viewModel.executeRules.isEmpty {
                UnifiedCardSection(title: Text("Deployed Managed Rulesets (\(viewModel.executeRules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.executeRules.enumerated()), id: \.element.id) { index, rule in
                            ManagedRulesetRowView(
                                name: viewModel.displayName(for: rule),
                                rule: rule,
                                deployment: ManagedRulesetOverrides.deployment(of: rule),
                                onEdit: { ruleToEdit = rule },
                                onToggle: {
                                    HapticManager.selection()
                                    Task {
                                        if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                                            ToastManager.shared.showSuccess(
                                                rule.enabled ? LocalizedStringKey("Managed Ruleset Disabled") : LocalizedStringKey("Managed Ruleset Enabled")
                                            )
                                        }
                                    }
                                }
                            )
                            .unifiedCardRow()
                            .contextMenu {
                                Button {
                                    ruleToEdit = rule
                                } label: {
                                    Label("Edit Rule", systemImage: AppSymbol.edit)
                                }
                            }
                            .accessibilityAction(named: Text("Edit Rule")) { ruleToEdit = rule }
                            if index < viewModel.executeRules.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }, footer: {
                    if viewModel.exceptionCount > 0 {
                        FeatureFooter(text: "\(viewModel.exceptionCount) exception rules run before these rulesets. Manage them in the Cloudflare dashboard.")
                    }
                })
            }
        }
        .navigationTitle("Managed Rules")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Managed Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            // No full-screen empty state: it would cover the plan rows above.
            isEmpty: false,
            onRetry: { Task { await viewModel.fetch(zoneId: zoneId) } }
        )
        .sheet(item: $ruleToEdit) { rule in
            ManagedRulesetOverrideSheet(zoneId: zoneId, rule: rule, name: viewModel.displayName(for: rule), viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData {
                await viewModel.fetch(zoneId: zoneId)
            }
        }
    }

    private func planRow(title: LocalizedStringKey, feature: CloudflareFeature) -> some View {
        IconListRow(title: Text(title), systemImage: AppSymbol.managedRuleset) {
            PlanBadge(feature: feature, zoneId: zoneId)
        }
    }
}

// MARK: - ManagedRulesetRowView

struct ManagedRulesetRowView: View {
    let name: String
    let rule: WAFRule
    let deployment: ManagedDeployment
    let onEdit: () -> Void
    let onToggle: () -> Void

    /// Override summary as one wrapping subtitle; three capsules overflowed on small phones.
    private var subtitle: Text {
        var parts = [
            Text(ManagedRulesetLabels.action(deployment.overrideAction)),
            Text(ManagedRulesetLabels.status(deployment.overrideEnabled))
        ]
        let overrides = deployment.tagOverrideCount + deployment.ruleOverrideCount
        if overrides > 0 {
            parts.append(Text("\(overrides) Custom Overrides"))
        }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(verbatim: " · ") + $1 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            HStack(spacing: DesignTokens.Spacing.md) {
                Button(action: onEdit) {
                    IconListRow(
                        title: Text(verbatim: name),
                        subtitle: subtitle,
                        systemImage: AppSymbol.managedRuleset,
                        isActive: rule.enabled
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Edit Rule"))
                Toggle(isOn: Binding(get: { rule.enabled }, set: { _ in onToggle() })) {}
                    .labelsHidden()
                    .accessibilityLabel(Text(verbatim: name))
            }
            if rule.expression != "true" {
                RuleExpressionText(expression: rule.expression)
                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
    }
}

// MARK: - Labels

enum ManagedRulesetLabels {
    static func action(_ action: String?) -> LocalizedStringKey {
        switch action {
        case nil: return "Default Actions"
        case "block": return "Block"
        case "log": return "Log"
        case "js_challenge": return "Non-Interactive Challenge"
        case "managed_challenge": return "Managed Challenge"
        case "challenge": return "Interactive Challenge"
        case let other?: return LocalizedStringKey(other)
        }
    }

    static func status(_ enabled: Bool?) -> LocalizedStringKey {
        switch enabled {
        case nil: return "Default Rules"
        case true?: return "All Rules Enabled"
        case false?: return "All Rules Disabled"
        }
    }
}

// MARK: - ManagedRulesetOverrideSheet

struct ManagedRulesetOverrideSheet: View {
    let zoneId: String
    let rule: WAFRule
    let name: String
    @ObservedObject var viewModel: ManagedWAFViewModel
    @Environment(\.dismiss) private var dismiss

    /// Empty string = Default (no override).
    @State private var action: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: action), String(describing: status)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    /// "default" / "enabled" / "disabled".
    @State private var status: String
    private let initialAction: String
    private let initialStatus: String
    @State private var isSaving = false
    @State private var saveError: String?

    init(zoneId: String, rule: WAFRule, name: String, viewModel: ManagedWAFViewModel) {
        self.zoneId = zoneId
        self.rule = rule
        self.name = name
        self.viewModel = viewModel
        let deployment = ManagedRulesetOverrides.deployment(of: rule)
        _action = State(initialValue: deployment.overrideAction ?? "")
        _status = State(initialValue: deployment.overrideEnabled.map { $0 ? "enabled" : "disabled" } ?? "default")
        initialAction = deployment.overrideAction ?? ""
        initialStatus = deployment.overrideEnabled.map { $0 ? "enabled" : "disabled" } ?? "default"
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledValueRow(title: "Ruleset", value: name)
                }

                UnifiedCardSection {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Ruleset Action", icon: AppSymbol.waf,
                            selection: action,
                            options: [FeatureOption(value: "", title: "Default")]
                                + ManagedRulesetOverrides.rulesetActions.map {
                                    FeatureOption(value: $0, title: ManagedRulesetLabels.action($0))
                                }
                        ) { action = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Ruleset Status", icon: AppSymbol.managedRuleset,
                            selection: status,
                            options: [
                                FeatureOption(value: "default", title: "Default"),
                                FeatureOption(value: "enabled", title: "Enable All Rules"),
                                FeatureOption(value: "disabled", title: "Disable All Rules")
                            ]
                        ) { status = $0 }
                            .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(
                        text: "Ruleset overrides apply to every rule; tag and rule overrides set in the Cloudflare dashboard are kept and take precedence."
                    )
                }

                PlanAwareErrorSection(message: saveError)
            }
            .navigationTitle("Overrides")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .fontWeight(DesignTokens.Weight.semibold)
                            .disabled(action == initialAction && status == initialStatus)
                    }
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func save() async {
        isSaving = true
        saveError = nil
        let enabled: Bool? = status == "default" ? nil : (status == "enabled")
        let ok = await viewModel.saveOverrides(zoneId: zoneId, rule: rule, action: action.isEmpty ? nil : action, rulesetEnabled: enabled)
        isSaving = false
        if ok {
            ToastManager.shared.showSuccess("Overrides Saved")
            dismiss()
        } else {
            saveError = viewModel.errorMessage ?? String(localized: "Unknown error")
        }
    }
}
