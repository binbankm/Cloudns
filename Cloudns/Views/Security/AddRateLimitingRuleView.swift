import SwiftUI

// MARK: - AddRateLimitingRuleView

// Apple HIG Compliant Cloudflare Rate Limiting Rule Editor

struct AddRateLimitingRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: RateLimitingViewModel
    /// Rule being edited; `nil` creates a new rule.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var ruleName = ""
    @State private var pathFilter = ""
    /// Full expression, used when editing (an existing rule may match on anything, not just a path).
    @State private var rawExpression = ""
    @State private var action = "block"

    @State private var period: Int = 10
    @State private var requests: String = "50"
    @State private var timeout: Int = 10

    @State private var isSubmitting = false
    @ObservedObject private var planStore = ZonePlanStore.shared

    init(zoneId: String, viewModel: RateLimitingViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        self.editingRule = rule
        if let rule {
            _ruleName = State(initialValue: rule.description ?? "")
            _rawExpression = State(initialValue: rule.expression)
            _action = State(initialValue: rule.action)
            if let limit = rule.ratelimit {
                _period = State(initialValue: limit.period)
                _requests = State(initialValue: String(limit.requests_per_period))
                if let timeout = limit.mitigation_timeout, timeout > 0 {
                    _timeout = State(initialValue: timeout)
                }
            }
        }
    }

    enum Field { case name, path, requests }
    @FocusState private var focusedField: Field?

    let actions = [
        ("Block", "block"),
        ("Managed Challenge", "managed_challenge"),
        ("JS Challenge", "js_challenge"),
        ("Log", "log")
    ]

    let periods = [
        (10, "10 seconds"),
        (60, "1 minute"),
        (120, "2 minutes"),
        (300, "5 minutes"),
        (600, "10 minutes"),
        (3600, "1 hour")
    ]

    let timeouts = [
        (10, "10 seconds"),
        (60, "1 minute"),
        (600, "10 minutes"),
        (3600, "1 hour"),
        (86400, "1 day")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Rule Details"), footer: FeatureFooter(text: "Protect your site from DDoS and brute force attacks.")) {
                    LabeledFormField(
                        title: "Rule Name", text: $ruleName,
                        prompt: String(localized: "e.g. Protect login")
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .name)
                    .onSubmit { focusedField = .path }
                    if editingRule == nil {
                        LabeledFormField(
                            title: "Path Filter (Optional)", text: $pathFilter,
                            prompt: String(localized: "e.g. /login"), keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.next)
                        .focused($focusedField, equals: .path)
                        .onSubmit { focusedField = .requests }
                    }
                }

                if editingRule != nil {
                    Section(header: Text("Expression")) {
                        TextEditor(text: $rawExpression)
                            .frame(minHeight: 80)
                            .font(.footnote.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        RegexPlanNotice(expression: rawExpression, zoneId: zoneId)
                    }
                }

                Section(header: Text("Rate Limit Configuration"), footer: optionLimitFooter) {
                    Picker("Time Window", selection: $period) {
                        ForEach(availablePeriods, id: \.0) { val, name in
                            Text(LocalizedStringKey(name)).tag(val)
                        }
                    }
                    .selectableMenuValue()

                    LabeledFormField(
                        title: "Requests Per Window", text: $requests,
                        prompt: "50", keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: .requests)
                }

                Section(header: Text("Then…"), footer: logActionFooter) {
                    Picker("Take Action", selection: $action) {
                        ForEach(actionOptions, id: \.1) { name, val in
                            Text(LocalizedStringKey(name)).tag(val)
                        }
                    }
                    .selectableMenuValue()

                    if showsDuration {
                        Picker("For a duration of", selection: $timeout) {
                            ForEach(availableTimeouts, id: \.0) { val, name in
                                Text(LocalizedStringKey(name)).tag(val)
                            }
                        }
                        .selectableMenuValue()
                    }
                }
                .onChange(of: period) { _ in normalizeTimeout() }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingRule == nil ? LocalizedStringKey("New Rate Limit") : LocalizedStringKey("Edit Rate Limit"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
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
                    .disabled(
                        ruleName.isEmpty || requests.isEmpty || Int(requests) == nil || isSubmitting
                            || (editingRule != nil && trimmedRawExpression.isEmpty)
                    )
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: Plan limits (waf/rate-limiting-rules, updated 2026-12-18)

    private var tier: PlanTier { planStore.tier(for: zoneId) }

    private var availablePeriods: [(Int, String)] {
        let allowed = Set(CloudflareFeatureCatalog.filterOptions(periods.map { $0.0 }, max: CloudflareFeatureCatalog.maxRateLimitPeriod(tier: tier)))
        return Self.keeping(period, in: periods.filter { allowed.contains($0.0) })
    }

    /// Plan limit plus Cloudflare's rule that the duration must be 0 or at least the period (code 20156).
    private var availableTimeouts: [(Int, String)] {
        let planAllowed = CloudflareFeatureCatalog.filterOptions(timeouts.map { $0.0 }, max: CloudflareFeatureCatalog.maxRateLimitTimeout(tier: tier))
        let allowed = Set(RateLimitRules.validTimeouts(planAllowed, period: period))
        let options = timeouts.filter { allowed.contains($0.0) }
        guard RateLimitRules.isValid(timeout: timeout, period: period) else { return options }
        return Self.keeping(timeout, in: options)
    }

    private func normalizeTimeout() {
        let planAllowed = CloudflareFeatureCatalog.filterOptions(timeouts.map { $0.0 }, max: CloudflareFeatureCatalog.maxRateLimitTimeout(tier: tier))
        let normalized = RateLimitRules.normalizedTimeout(timeout, period: period, options: planAllowed)
        if normalized != timeout { timeout = normalized }
    }

    /// Keeps a value the edited rule already uses selectable even when it is not a preset.
    private static func keeping(_ value: Int, in options: [(Int, String)]) -> [(Int, String)] {
        guard !options.contains(where: { $0.0 == value }) else { return options }
        return (options + [(value, "\(value) s")]).sorted { $0.0 < $1.0 }
    }

    private var actionOptions: [(String, String)] {
        let allowed = Set(RateLimitRules.allowedActions(tier: tier))
        let options = actions.filter { allowed.contains($0.1) }
        guard !options.contains(where: { $0.1 == action }) else { return options }
        return options + [(action, action)]
    }

    private var trimmedRawExpression: String {
        rawExpression.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Free/Pro/Business must use `mitigation_timeout: 0` (throttling) with challenge actions;
    /// Enterprise can always set a duration (waf/rate-limiting-rules/parameters).
    private var showsDuration: Bool {
        RateLimitRules.usesDuration(action: action, tier: tier)
    }

    @ViewBuilder
    private var optionLimitFooter: some View {
        if tier.isKnown {
            FeatureFooter(text: "Time window and block duration options follow the current plan (\(tier.displayName)).")
        } else {
            FeatureFooter(text: "Plan unknown: all options are shown and Cloudflare decides which are accepted.")
        }
    }

    /// The rate limiting docs do not list the Log action per plan; the custom rules docs say Log is
    /// Enterprise-only. Not blocked here, only noted.
    @ViewBuilder
    private var logActionFooter: some View {
        if tier == .free {
            FeatureFooter(text: "On the Free plan Cloudflare only accepts the Block action, with a 10-second window and a 10-second block.")
        } else if showsDuration {
            FeatureFooter(text: "The block duration must be at least the time window.")
        }
        if action == "log" && tier != .enterprise {
            FeatureFooter(
                text: "Cloudflare's rate limiting docs do not state which plans can use Log; for custom rules it is Enterprise-only. Cloudflare decides."
            )
        }
    }

    private func submitRule() async {
        guard let requestCount = Int(requests) else { return }
        isSubmitting = true

        let ratelimit = RateLimitConfig(
            characteristics: editingRule?.ratelimit?.characteristics ?? ["ip.src", "cf.colo.id"],
            mitigation_timeout: showsDuration ? timeout : 0,
            period: period,
            requests_per_period: requestCount
        )

        let succeeded: Bool
        if let rule = editingRule {
            let edit = RuleEdit(
                action: action,
                expression: trimmedRawExpression,
                description: ruleName,
                enabled: rule.enabled,
                ratelimit: ratelimit,
                actionParameters: nil,
                managedActionParameterKeys: []
            )
            succeeded = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else {
            let expr: String
            let trimmedPath = pathFilter.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedPath.isEmpty {
                expr = "http.request.uri.path contains \"\(trimmedPath)\""
            } else {
                expr = "true"
            }
            succeeded = await viewModel.saveNewRule(
                zoneId: zoneId,
                phase: RateLimitingViewModel.phase,
                action: action,
                expression: expr,
                description: ruleName,
                enabled: true,
                ratelimit: ratelimit
            )
        }

        isSubmitting = false
        if succeeded {
            ToastManager.shared.showSuccess(editingRule == nil ? "Rate Limit Created" : "Rate Limit Updated")
            dismiss()
        }
    }
}
