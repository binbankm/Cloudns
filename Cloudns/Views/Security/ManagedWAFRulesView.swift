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
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            Section {
                planRow(title: "Cloudflare Free Managed Ruleset", feature: .wafFreeManagedRuleset)
                planRow(title: "Cloudflare Managed Ruleset", feature: .wafManagedRuleset)
            } header: {
                Text("Plan")
            } footer: {
                FeatureFooter(text: "On the Free plan Cloudflare deploys the Free Managed Ruleset by default; it may not appear in the list below.")
            }

            if !viewModel.executeRules.isEmpty {
                Section {
                    ForEach(viewModel.executeRules) { rule in
                        ManagedRulesetRowView(
                            name: viewModel.displayName(for: rule),
                            rule: rule,
                            deployment: ManagedRulesetOverrides.deployment(of: rule),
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
                        .contentShape(Rectangle())
                        .onTapGesture { ruleToEdit = rule }
                        .swipeActions(edge: .leading) {
                            RuleEditSwipeButton { ruleToEdit = rule }
                        }
                    }
                } header: {
                    Text("Deployed Managed Rulesets (\(viewModel.executeRules.count))")
                } footer: {
                    if viewModel.exceptionCount > 0 {
                        FeatureFooter(text: "\(viewModel.exceptionCount) exception rules run before these rulesets. Manage them in the Cloudflare dashboard.")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await viewModel.fetch(zoneId: zoneId)
        }
        .navigationTitle("Managed Rules")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Managed Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.executeRules.isEmpty && viewModel.errorMessage == nil,
            empty: .init(
                title: "No Managed Rulesets",
                systemImage: AppSymbol.managedRuleset,
                description: "No managed ruleset is deployed in this zone's entry point. Deploy one in the Cloudflare dashboard."
            ),
            onRetry: { Task { await viewModel.fetch(zoneId: zoneId) } }
        )
        .sheet(item: $ruleToEdit) { rule in
            ManagedRulesetOverrideSheet(zoneId: zoneId, rule: rule, name: viewModel.displayName(for: rule), viewModel: viewModel)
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
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                IconListRow(
                    title: Text(verbatim: name),
                    systemImage: AppSymbol.managedRuleset,
                    isActive: rule.enabled
                )
                Toggle(isOn: Binding(get: { rule.enabled }, set: { _ in onToggle() })) {}
                    .labelsHidden()
            }
            if rule.expression != "true" {
                RuleExpressionText(expression: rule.expression)
                    .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }
            HStack(spacing: 6) {
                Text(ManagedRulesetLabels.action(deployment.overrideAction))
                    .capsuleBadge(.neutral)
                Text(ManagedRulesetLabels.status(deployment.overrideEnabled))
                    .capsuleBadge(.neutral)
                if deployment.tagOverrideCount + deployment.ruleOverrideCount > 0 {
                    Text("\(deployment.tagOverrideCount + deployment.ruleOverrideCount) Custom Overrides")
                        .capsuleBadge(.neutral)
                }
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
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
    /// "default" / "enabled" / "disabled".
    @State private var status: String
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
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledValueRow(title: "Ruleset", value: name)
                }

                Section {
                    Picker("Ruleset Action", selection: $action) {
                        Text("Default").tag("")
                        ForEach(ManagedRulesetOverrides.rulesetActions, id: \.self) { value in
                            Text(ManagedRulesetLabels.action(value)).tag(value)
                        }
                    }
                    .selectableMenuValue()
                    Picker("Ruleset Status", selection: $status) {
                        Text("Default").tag("default")
                        Text("Enable All Rules").tag("enabled")
                        Text("Disable All Rules").tag("disabled")
                    }
                    .selectableMenuValue()
                } footer: {
                    FeatureFooter(
                        text: "Ruleset overrides apply to every rule; tag and rule overrides set in the Cloudflare dashboard are kept and take precedence."
                    )
                }

                PlanAwareErrorSection(message: saveError)
            }
            .navigationTitle("Overrides")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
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
            saveError = viewModel.errorMessage
        }
    }
}
