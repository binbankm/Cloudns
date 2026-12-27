import SwiftUI

// MARK: - AddCacheRuleView

struct AddCacheRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: CacheRulesViewModel
    /// Rule being edited; `nil` creates a new rule.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var ruleName = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: ruleName),
            String(describing: expression),
            String(describing: cacheEligibility),
            String(describing: edgeTtlMode),
            String(describing: edgeTtlValue),
            String(describing: browserTtlMode),
            String(describing: browserTtlValue)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    /// Which requests the rule applies to (Rules language expression).
    /// Empty for a new rule; the example is the field's placeholder.
    @State private var expression = ""
    @State private var cacheEligibility = "eligible"

    @State private var edgeTtlMode = "respect_origin"
    @State private var edgeTtlValue = "3600"

    @State private var browserTtlMode = "respect_origin"
    @State private var browserTtlValue = "14400"

    @State private var isSubmitting = false
    @ObservedObject private var planStore = ZonePlanStore.shared
    @FocusState private var focusedField: String?

    static let exampleExpression = "(http.request.uri.path contains \"/\")"

    init(zoneId: String, viewModel: CacheRulesViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        self.editingRule = rule
        guard let rule else { return }
        _ruleName = State(initialValue: rule.description ?? "")
        _expression = State(initialValue: rule.expression)
        let params = rule.action_parameters
        _cacheEligibility = State(initialValue: params?.cache == false ? "bypass" : "eligible")
        if let edge = params?.edge_ttl {
            _edgeTtlMode = State(initialValue: edge.mode)
            if let value = edge.default_ttl { _edgeTtlValue = State(initialValue: String(value)) }
        }
        if let browser = params?.browser_ttl {
            _browserTtlMode = State(initialValue: browser.mode)
            if let value = browser.default_ttl { _browserTtlValue = State(initialValue: String(value)) }
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Rule Details") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Rule Name", text: $ruleName,
                            prompt: String(localized: "e.g. Cache static assets"),
                            keyboard: .asciiCapable, autocapitalization: .never
                        )
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: "ruleName")
                    }
                }

                UnifiedCardSection(title: Text("When incoming requests match…"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            RuleExpressionField(expression: $expression, example: Self.exampleExpression)
                            RegexPlanNotice(expression: expression, zoneId: zoneId)
                        }
                        .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Rules language expression, e.g. (http.request.uri.path wildcard \"/assets/*\").")
                })

                UnifiedCardSection(title: "Cache Eligibility") {
                    UnifiedCardGroup {
                        Picker("Eligibility", selection: $cacheEligibility) {
                            Text("Eligible for cache").tag("eligible")
                            Text("Bypass Cache").tag("bypass")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .unifiedCardRow()
                    }
                }

                if cacheEligibility == "eligible" {
                    UnifiedCardSection(title: Text("Edge TTL"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            DropdownMenuRow(
                                title: "Mode", icon: AppSymbol.cache,
                                selection: edgeTtlMode,
                                options: [
                                    FeatureOption(value: "respect_origin", title: "Respect Origin"),
                                    FeatureOption(value: "override_origin", title: "Override Origin"),
                                    FeatureOption(value: "bypass_by_default", title: "Bypass by Default")
                                ] + (["respect_origin", "override_origin", "bypass_by_default"].contains(edgeTtlMode)
                                    ? [] : [FeatureOption(value: edgeTtlMode, verbatim: edgeTtlMode)])
                            ) { edgeTtlMode = $0 }
                                .unifiedCardRow()

                            if edgeTtlMode == "override_origin" {
                                UnifiedCardDivider()
                            }
                            if edgeTtlMode == "override_origin" {
                                LabeledFormField(
                                    title: "Seconds", text: $edgeTtlValue,
                                    prompt: String(localized: "e.g. 3600"), keyboard: .numberPad, isTechnical: true
                                )
                                .submitLabel(.next)
                                .focused($focusedField, equals: "edgeTtl")
                            }
                        }
                    }, footer: {
                        edgeTTLFooter
                    })

                    UnifiedCardSection(title: Text("Browser TTL"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            DropdownMenuRow(
                                title: "Mode", icon: AppSymbol.openInSafari,
                                selection: browserTtlMode,
                                options: [
                                    FeatureOption(value: "respect_origin", title: "Respect Origin"),
                                    FeatureOption(value: "override_origin", title: "Override Origin"),
                                    FeatureOption(value: "bypass_by_default", title: "Bypass by Default"),
                                    FeatureOption(value: "bypass", title: "Bypass Cache")
                                ] + (["respect_origin", "override_origin", "bypass_by_default", "bypass"].contains(browserTtlMode)
                                    ? [] : [FeatureOption(value: browserTtlMode, verbatim: browserTtlMode)])
                            ) { browserTtlMode = $0 }
                                .unifiedCardRow()

                            if browserTtlMode == "override_origin" {
                                UnifiedCardDivider()
                            }
                            if browserTtlMode == "override_origin" {
                                LabeledFormField(
                                    title: "Seconds", text: $browserTtlValue,
                                    prompt: String(localized: "e.g. 14400"), keyboard: .numberPad, isTechnical: true
                                )
                                .submitLabel(.done)
                                .focused($focusedField, equals: "browserTtl")
                            }
                        }
                    }, footer: {
                        FeatureFooter(text: "How long resources are cached in visitor browsers.")
                    })
                }

                if let errorMessage = viewModel.errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? LocalizedStringKey("New Cache Rule") : LocalizedStringKey("Edit Cache Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await submitRule()
                        }
                    }
                    .fontWeight(DesignTokens.Weight.semibold)
                    .disabled(trimmedName.isEmpty || trimmedExpression.isEmpty || isSubmitting || !ttlValuesAreValid)
                }
            }
            .interactiveDismissDisabled(isSubmitting || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSubmitting)
            .onAppear { viewModel.errorMessage = nil }
        }
    }

    // MARK: Plan limits

    /// Minimum Edge TTL from the catalog (Business uses the conservative 1800 s, see catalog note).
    private var minimumEdgeTTL: Int? {
        CloudflareFeatureCatalog.minimumEdgeTTL(tier: planStore.tier(for: zoneId))
    }

    private var isEdgeTTLBelowMinimum: Bool {
        guard cacheEligibility == "eligible", edgeTtlMode == "override_origin",
              let minimum = minimumEdgeTTL, let value = Int(edgeTtlValue) else { return false }
        return value < minimum
    }

    @ViewBuilder
    private var edgeTTLFooter: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            FeatureFooter(text: "How long resources are cached on Cloudflare's edge network.")
            if let minimum = minimumEdgeTTL {
                if isEdgeTTLBelowMinimum {
                    Label {
                        Text("Minimum Edge TTL on the current plan (\(planStore.tier(for: zoneId).displayName)): \(minimum) seconds.")
                    } icon: {
                        Image(systemName: AppSymbol.warning)
                    }
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(StatusTone.warning.textColor)
                } else {
                    FeatureFooter(
                        text: "Minimum Edge TTL on the current plan (\(planStore.tier(for: zoneId).displayName)): \(minimum) seconds."
                    )
                }
            }
            if planStore.tier(for: zoneId) == .business {
                FeatureFooter(text: "Cloudflare docs disagree for Business (1 s vs 1800 s); the stricter 1800 s is used.")
            }
        }
    }

    private var trimmedName: String {
        ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedExpression: String {
        expression.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An override TTL must be a positive number of seconds (and meet the plan minimum);
    /// otherwise Save stays disabled instead of silently dropping the value.
    private var ttlValuesAreValid: Bool {
        guard cacheEligibility == "eligible" else { return true }
        if edgeTtlMode == "override_origin" {
            guard let value = Int(edgeTtlValue), value > 0, !isEdgeTTLBelowMinimum else { return false }
        }
        if browserTtlMode == "override_origin" {
            guard let value = Int(browserTtlValue), value > 0 else { return false }
        }
        return true
    }

    private func submitRule() async {
        isSubmitting = true

        var params = ActionParameters()
        params.cache = (cacheEligibility == "eligible")

        if params.cache == true {
            var edgeTtl = CacheEdgeTTL(mode: edgeTtlMode, default_ttl: nil)
            if edgeTtlMode == "override_origin", let val = Int(edgeTtlValue) {
                edgeTtl.default_ttl = val
            }
            params.edge_ttl = edgeTtl

            var browserTtl = CacheBrowserTTL(mode: browserTtlMode, default_ttl: nil)
            if browserTtlMode == "override_origin", let val = Int(browserTtlValue) {
                browserTtl.default_ttl = val
            }
            params.browser_ttl = browserTtl
        }

        let succeeded: Bool
        if let rule = editingRule {
            // Only the settings this form shows are replaced; cache key, status code TTLs, etc. are kept.
            let edit = RuleEdit(
                action: rule.action,
                expression: trimmedExpression,
                description: trimmedName,
                enabled: rule.enabled,
                ratelimit: nil,
                actionParameters: params,
                managedActionParameterKeys: ["cache", "edge_ttl", "browser_ttl"]
            )
            succeeded = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else {
            succeeded = await viewModel.saveNewRule(
                zoneId: zoneId,
                phase: CacheRulesViewModel.phase,
                action: "set_cache_settings",
                expression: trimmedExpression,
                description: trimmedName,
                enabled: true,
                actionParameters: params
            )
        }

        isSubmitting = false
        if succeeded {
            ToastManager.shared.showSuccess(editingRule == nil ? "Cache Rule Created" : "Cache Rule Updated")
            dismiss()
        }
    }
}
