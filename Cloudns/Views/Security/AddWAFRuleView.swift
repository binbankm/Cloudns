import SwiftUI

// MARK: - AddWAFRuleView

// Apple HIG Compliant Cloudflare WAF Rule Builder & Wireshark Filter Editor

struct AddWAFRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: WAFViewModel
    /// Rule being edited; `nil` creates a new rule.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var ruleName = ""
    @State private var action = "block"
    @State private var editorMode = 0 // 0: Visual Builder, 1: Raw Expression

    // Visual Builder states
    @State private var field = "ip.src"
    @State private var operatorType = "eq"
    @State private var value = ""

    // Raw Expression state
    @State private var rawExpression = ""

    // Skip action options (waf/custom-rules/skip/options): `ruleset: "current"` and/or `phases`.
    @State private var skipRemainingRules = true
    @State private var skipPhases: Set<String> = []

    @State private var isSubmitting = false
    @FocusState private var focusedField: FocusableField?
    @ObservedObject private var planStore = ZonePlanStore.shared

    init(zoneId: String, viewModel: WAFViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        self.editingRule = rule
        if let rule {
            _ruleName = State(initialValue: rule.description ?? "")
            _action = State(initialValue: rule.action)
            _editorMode = State(initialValue: 1)
            _rawExpression = State(initialValue: rule.expression)
            if rule.action == "skip" {
                _skipRemainingRules = State(initialValue: rule.action_parameters?.ruleset == "current")
                _skipPhases = State(initialValue: Set(rule.action_parameters?.phases ?? []))
            }
        }
    }

    /// Phases a custom rule can skip (waf/custom-rules/skip/options, updated 2026-10-13).
    static let skippablePhases: [(String, String)] = [
        ("All rate limiting rules", "http_ratelimit"),
        ("All managed rules", "http_request_firewall_managed"),
        ("All Super Bot Fight Mode rules", "http_request_sbfm")
    ]

    enum FocusableField {
        case name, value, rawExpression
    }

    let actions = [
        ("Block", "block"),
        ("Managed Challenge", "managed_challenge"),
        ("JS Challenge", "js_challenge"),
        ("Interactive Challenge", "challenge"),
        ("Log", "log"),
        ("Skip", "skip")
    ]

    let fields = [
        ("IP Address", "ip.src"),
        ("Country/Region", "ip.geoip.country"),
        ("ASN Number", "ip.geoip.asnum"),
        ("URI Path", "http.request.uri.path"),
        ("URI Query String", "http.request.uri.query"),
        ("HTTP Method", "http.request.method"),
        ("User Agent", "http.user_agent"),
        ("Hostname", "http.host"),
        ("Referer Header", "http.request.headers[\"referer\"]"),
        ("Threat Score (0-100)", "cf.threat_score")
    ]

    let operatorsForString = [
        ("Equals", "eq"),
        ("Does not equal", "ne"),
        ("Contains", "contains"),
        ("Does not contain", "not contains"),
        ("Starts with", "starts_with"),
        ("Ends with", "ends_with")
    ]

    let operatorsForIP = [
        ("Equals", "eq"),
        ("Does not equal", "ne"),
        ("In list", "in")
    ]

    let operatorsForNumber = [
        ("Equals", "eq"),
        ("Greater than", "gt"),
        ("Greater than or equal", "ge"),
        ("Less than", "lt"),
        ("Less than or equal", "le")
    ]

    var currentOperators: [(String, String)] {
        if field == "ip.src" || field == "ip.geoip.asnum" {
            return operatorsForIP
        } else if field == "cf.threat_score" {
            return operatorsForNumber
        }
        return operatorsForString
    }

    var body: some View {
        NavigationStack {
            Form {
                // Rule Details
                Section(header: Text("Rule Details")) {
                    LabeledFormField(
                        title: "Rule Name", text: $ruleName,
                        prompt: String(localized: "e.g. Block bad bots"),
                        keyboard: .asciiCapable, autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .name)

                    Picker("Editor Mode", selection: $editorMode) {
                        Text("Visual Builder").tag(0)
                        Text("Raw Expression").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 2)
                }

                // Quick Presets
                Section(header: Text("Quick Security Presets")) {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            presetButton("Shield WordPress") {
                                ruleName = "Protect WordPress Admin & XML-RPC"
                                field = "http.request.uri.path"
                                operatorType = "contains"
                                value = "/wp-login.php"
                                action = "managed_challenge"
                                rawExpression = "(http.request.uri.path contains \"/wp-login.php\" "
                                    + "or http.request.uri.path contains \"/xmlrpc.php\")"
                            }

                            presetButton("Block Malicious Bots") {
                                ruleName = "Block Vulnerability Scanners"
                                field = "http.user_agent"
                                operatorType = "contains"
                                value = "sqlmap"
                                action = "block"
                                rawExpression = "(http.user_agent contains \"sqlmap\" or http.user_agent contains \"nikto\" "
                                    + "or http.user_agent contains \"nmap\")"
                            }

                            presetButton("Challenge Foreign Traffic") {
                                ruleName = "Challenge Non-Domestic Visitors"
                                field = "ip.geoip.country"
                                operatorType = "ne"
                                value = "US"
                                action = "managed_challenge"
                                rawExpression = "(ip.geoip.country ne \"US\")"
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                }

                if editorMode == 0 {
                    // Visual Builder Section
                    Section(header: Text("When incoming requests match…")) {
                        Picker("Field", selection: $field) {
                            ForEach(fields, id: \.1) { name, val in
                                Text(LocalizedStringKey(name)).tag(val)
                            }
                        }
                        .selectableMenuValue()

                        Picker("Operator", selection: $operatorType) {
                            ForEach(currentOperators, id: \.1) { name, val in
                                Text(LocalizedStringKey(name)).tag(val)
                            }
                        }
                        .selectableMenuValue()
                        .onChange(of: field) { _ in
                            operatorType = currentOperators.first?.1 ?? "eq"
                        }

                        if field == "ip.geoip.country" {
                            LabeledFormField(
                                title: "Value", text: $value,
                                prompt: String(localized: "e.g. CN, US, RU"),
                                keyboard: .asciiCapable, isTechnical: true, autocapitalization: .characters
                            )
                            .focused($focusedField, equals: .value)
                        } else if field == "ip.geoip.asnum" || field == "cf.threat_score" {
                            LabeledFormField(
                                title: "Value", text: $value,
                                prompt: String(localized: "e.g. 12345"),
                                keyboard: .numberPad, isTechnical: true
                            )
                            .focused($focusedField, equals: .value)
                        } else if field == "ip.src" {
                            LabeledFormField(
                                title: "Value", text: $value,
                                prompt: String(localized: "e.g. 1.1.1.1 or 1.2.3.0/24"),
                                keyboard: .numbersAndPunctuation, isTechnical: true
                            )
                            .focused($focusedField, equals: .value)
                        } else if field == "http.request.method" {
                            Picker("Method", selection: $value) {
                                Text(verbatim: "GET").tag("GET")
                                Text(verbatim: "POST").tag("POST")
                                Text(verbatim: "PUT").tag("PUT")
                                Text(verbatim: "DELETE").tag("DELETE")
                                Text(verbatim: "HEAD").tag("HEAD")
                            }
                            .selectableMenuValue()
                        } else {
                            LabeledFormField(
                                title: "Value", text: $value,
                                keyboard: .asciiCapable, autocapitalization: .never
                            )
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .value)
                        }
                    }
                } else {
                    // Raw Expression Section
                    Section(header: Text("Wireshark Filter Expression"),
                            footer: FeatureFooter(text: "Write native Cloudflare Ruleset expressions using Wireshark filter syntax.")) {
                        TextEditor(text: $rawExpression)
                            .frame(minHeight: 100)
                            .font(.footnote.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .focused($focusedField, equals: .rawExpression)
                        RegexPlanNotice(expression: rawExpression, zoneId: zoneId)
                    }
                }

                Section(header: Text("Then…"), footer: wafActionFooter) {
                    Picker("Take Action", selection: $action) {
                        ForEach(availableActions, id: \.1) { name, val in
                            Text(LocalizedStringKey(name)).tag(val)
                        }
                    }
                    .selectableMenuValue()
                }

                if action == "skip" {
                    skipOptionsSection
                }

                Section(header: Text("Generated Expression Preview")) {
                    if finalEffectiveExpression.isEmpty {
                        InlineEmptyRow("No expression configured")
                    } else {
                        RuleExpressionText(expression: finalEffectiveExpression)
                    }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingRule == nil ? LocalizedStringKey("New WAF Rule") : LocalizedStringKey("Edit WAF Rule"))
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
                    .disabled(ruleName.isEmpty || finalEffectiveExpression.isEmpty || isSubmitting || !skipSelectionIsValid)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
        }
    }
}

extension AddWAFRuleView {
    @ViewBuilder
    private func presetButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.impact(.light)
            action()
        } label: {
            CapsuleBadge(title, tone: .accent, systemImage: AppSymbol.sparkles)
                .frame(minHeight: LayoutSpacing.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var generatedVisualExpression: String {
        guard !value.isEmpty else { return "" }

        let needsQuotes = (field != "ip.src" && field != "ip.geoip.asnum" && field != "ip.geoip.country"
            && field != "cf.threat_score" && operatorType != "in")
            || field == "http.request.uri.path" || field == "http.user_agent" || field == "http.host"
            || field == "http.request.method" || field == "http.request.uri.query"

        var formattedValue = value
        if field == "ip.geoip.country" || field == "http.request.method" {
            formattedValue = "\"\(value.uppercased())\""
        } else if needsQuotes {
            formattedValue = "\"\(value)\""
        }

        return "(\(field) \(operatorType) \(formattedValue))"
    }

    /// Log is Enterprise-only for WAF custom rules (waf/custom-rules, updated 2026-10-16).
    /// Unknown plans keep every action and Cloudflare decides.
    private var availableActions: [(String, String)] {
        let tier = planStore.tier(for: zoneId)
        let allowed = Set(CloudflareFeatureCatalog.allowedWAFActions(actions.map { $0.1 }, tier: tier))
        var result = actions.filter { allowed.contains($0.1) }
        // Keep the rule's current action selectable when editing, even if the form does not offer it.
        if let current = editingRule?.action, !result.contains(where: { $0.1 == current }) {
            result.append((actions.first(where: { $0.1 == current })?.0 ?? current, current))
        }
        return result
    }

    private var skipOptionsSection: some View {
        Section(header: Text("Skip"), footer: FeatureFooter(text: "Select at least one component to skip.")) {
            FeatureToggleRow(
                title: "All remaining custom rules", icon: AppSymbol.rules,
                settingId: nil,
                isOn: $skipRemainingRules.wrappedValue
            ) { $skipRemainingRules.wrappedValue = $0 }
            ForEach(Self.skippablePhases, id: \.1) { title, phase in
                FeatureToggleRow(
                    title: LocalizedStringKey(title), icon: skipPhaseIcon(phase),
                    settingId: nil,
                    isOn: skipPhases.contains(phase)
                ) { isOn in
                    if isOn {
                        skipPhases.insert(phase)
                    } else {
                        skipPhases.remove(phase)
                    }
                }
            }
        }
    }

    private func skipPhaseIcon(_ phase: String) -> String {
        switch phase {
        case "http_ratelimit": return AppSymbol.rateLimit
        case "http_request_firewall_managed": return AppSymbol.managedRuleset
        default: return AppSymbol.shield
        }
    }

    private var skipSelectionIsValid: Bool {
        action != "skip" || skipRemainingRules || !skipPhases.isEmpty
    }

    /// Skip rules must say what they skip; other actions in this form take no parameters.
    private var skipActionParameters: ActionParameters? {
        guard action == "skip" else { return nil }
        var params = ActionParameters()
        params.ruleset = skipRemainingRules ? "current" : nil
        let phases = Self.skippablePhases.map(\.1).filter { skipPhases.contains($0) }
        params.phases = phases.isEmpty ? nil : phases
        return params
    }

    @ViewBuilder
    private var wafActionFooter: some View {
        let tier = planStore.tier(for: zoneId)
        if CloudflareFeatureCatalog.isBlocked(.wafLogAction, tier: tier) {
            FeatureFooter(text: "The Log action is only available on Enterprise plans (current plan: \(tier.displayName)).")
        } else if !tier.isKnown {
            FeatureFooter(text: "Per Cloudflare docs, the Log action is Enterprise-only. Plan unknown, so Cloudflare decides.")
        }
    }

    private var finalEffectiveExpression: String {
        if editorMode == 1 {
            return rawExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            return generatedVisualExpression
        }
    }

    private func submitRule() async {
        isSubmitting = true
        let expression = finalEffectiveExpression
        let succeeded: Bool
        if let rule = editingRule {
            let edit = RuleEdit(
                action: action,
                expression: expression,
                description: ruleName,
                enabled: rule.enabled,
                ratelimit: nil,
                actionParameters: skipActionParameters,
                managedActionParameterKeys: action == "skip" ? ["ruleset", "phases"] : []
            )
            succeeded = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else {
            succeeded = await viewModel.saveNewRule(
                zoneId: zoneId,
                phase: WAFViewModel.phase,
                action: action,
                expression: expression,
                description: ruleName,
                enabled: true,
                actionParameters: skipActionParameters
            )
        }
        isSubmitting = false
        if succeeded {
            ToastManager.shared.showSuccess(editingRule == nil ? "WAF Rule Created" : "WAF Rule Updated")
            dismiss()
        }
    }
}
