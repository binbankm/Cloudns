import SwiftUI

// MARK: - AddCacheRuleView

// Apple HIG Compliant Cloudflare Cache Rule Editor

struct AddCacheRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: CacheRulesViewModel
    /// Rule being edited; `nil` creates a new rule.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var ruleName = ""
    /// Which requests the rule applies to (Rules language expression).
    @State private var expression = Self.defaultExpression
    @State private var cacheEligibility = "eligible"

    @State private var edgeTtlMode = "respect_origin"
    @State private var edgeTtlValue = "3600"

    @State private var browserTtlMode = "respect_origin"
    @State private var browserTtlValue = "14400"

    @State private var isSubmitting = false
    @ObservedObject private var planStore = ZonePlanStore.shared
    @FocusState private var focusedField: String?

    static let defaultExpression = "(http.request.uri.path contains \"/\")"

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
            Form {
                Section(header: Text("Rule Details")) {
                    LabeledFormField(
                        title: "Rule Name", text: $ruleName,
                        prompt: String(localized: "e.g. Cache static assets"),
                        keyboard: .asciiCapable, autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focusedField, equals: "ruleName")
                    .onSubmit { focusedField = "edgeTtl" }
                }

                Section(header: Text("When incoming requests match…"),
                        footer: FeatureFooter(text: "Rules language expression, e.g. (http.request.uri.path wildcard \"/assets/*\").")) {
                    TextEditor(text: $expression)
                        .frame(minHeight: 70)
                        .font(.footnote.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    RegexPlanNotice(expression: expression, zoneId: zoneId)
                }

                Section(header: Text("Cache Eligibility")) {
                    Picker("Eligibility", selection: $cacheEligibility) {
                        Text("Eligible for cache").tag("eligible")
                        Text("Bypass Cache").tag("bypass")
                    }
                    .pickerStyle(.segmented)
                }

                if cacheEligibility == "eligible" {
                    Section(header: Text("Edge TTL"), footer: edgeTTLFooter) {
                        Picker("Edge TTL Mode", selection: $edgeTtlMode) {
                            Text("Respect Origin").tag("respect_origin")
                            Text("Override Origin").tag("override_origin")
                            Text("Bypass by Default").tag("bypass_by_default")
                        }
                        .selectableMenuValue()

                        if edgeTtlMode == "override_origin" {
                            LabeledFormField(
                                title: "Seconds", text: $edgeTtlValue,
                                prompt: String(localized: "e.g. 3600"), keyboard: .numberPad, isTechnical: true
                            )
                            .submitLabel(.next)
                            .focused($focusedField, equals: "edgeTtl")
                        }
                    }

                    Section(header: Text("Browser TTL"), footer: FeatureFooter(text: "How long resources are cached in visitor browsers.")) {
                        Picker("Browser TTL Mode", selection: $browserTtlMode) {
                            Text("Respect Origin").tag("respect_origin")
                            Text("Override Origin").tag("override_origin")
                            Text("Bypass by Default").tag("bypass_by_default")
                            Text("Bypass Cache").tag("bypass")
                        }
                        .selectableMenuValue()

                        if browserTtlMode == "override_origin" {
                            LabeledFormField(
                                title: "Seconds", text: $browserTtlValue,
                                prompt: String(localized: "e.g. 14400"), keyboard: .numberPad, isTechnical: true
                            )
                            .submitLabel(.done)
                            .focused($focusedField, equals: "browserTtl")
                        }
                    }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingRule == nil ? LocalizedStringKey("New Cache Rule") : LocalizedStringKey("Edit Cache Rule"))
            .onAppear {
                if let minimum = minimumEdgeTTL, (Int(edgeTtlValue) ?? 0) < minimum {
                    edgeTtlValue = String(minimum)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await submitRule()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(ruleName.isEmpty || trimmedExpression.isEmpty || isSubmitting || isEdgeTTLBelowMinimum)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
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
        VStack(alignment: .leading, spacing: 4) {
            FeatureFooter(text: "How long resources are cached on Cloudflare's edge network.")
            if let minimum = minimumEdgeTTL {
                if isEdgeTTLBelowMinimum {
                    Label {
                        Text("Minimum Edge TTL on the current plan (\(planStore.tier(for: zoneId).displayName)): \(minimum) seconds.")
                    } icon: {
                        Image(systemName: AppSymbol.warning)
                    }
                    .font(.footnote)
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

    private var trimmedExpression: String {
        expression.trimmingCharacters(in: .whitespacesAndNewlines)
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
                description: ruleName,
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
                description: ruleName,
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
