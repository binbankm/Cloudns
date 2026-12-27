import SwiftUI

// MARK: - AddWAFRuleView

struct AddWAFRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: WAFViewModel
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
            String(describing: action),
            String(describing: editorMode),
            String(describing: field),
            String(describing: operatorType),
            String(describing: value),
            String(describing: rawExpression),
            String(describing: skipRemainingRules),
            String(describing: skipPhases)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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
        if field == "ip.src" {
            return operatorsForIP
        } else if field == "ip.geoip.asnum" || field == "cf.threat_score" {
            return operatorsForNumber
        }
        return operatorsForString
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                // Rule Details
                UnifiedCardSection(title: "Rule Details") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Rule Name", text: $ruleName,
                            prompt: String(localized: "e.g. Block bad bots"),
                            keyboard: .asciiCapable, autocapitalization: .never
                        )
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .name)

                        UnifiedCardDivider()
                        Picker("Editor Mode", selection: $editorMode) {
                            Text("Visual Builder").tag(0)
                            Text("Raw Expression").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .unifiedCardRow()
                    }
                }

                // Quick Presets (new rules only: a preset must not overwrite an existing rule)
                if editingRule == nil {
                    UnifiedCardSection(title: "Quick Security Presets") {
                        UnifiedCardGroup {
                            presetButton("Shield WordPress") {
                                ruleName = "Protect WordPress Admin & XML-RPC"
                                field = "http.request.uri.path"
                                operatorType = "contains"
                                value = "/wp-login.php"
                                action = "managed_challenge"
                                rawExpression = "(http.request.uri.path contains \"/wp-login.php\" "
                                    + "or http.request.uri.path contains \"/xmlrpc.php\")"
                            }

                            UnifiedCardDivider()
                            presetButton("Block Malicious Bots") {
                                ruleName = "Block Vulnerability Scanners"
                                field = "http.user_agent"
                                operatorType = "contains"
                                value = "sqlmap"
                                action = "block"
                                rawExpression = "(http.user_agent contains \"sqlmap\" or http.user_agent contains \"nikto\" "
                                    + "or http.user_agent contains \"nmap\")"
                            }

                            UnifiedCardDivider()
                            presetButton("Challenge Foreign Traffic") {
                                ruleName = "Challenge Non-Domestic Visitors"
                                field = "ip.geoip.country"
                                operatorType = "ne"
                                value = "US"
                                action = "managed_challenge"
                                rawExpression = "(ip.geoip.country ne \"US\")"
                            }
                        }
                    }
                }

                if editorMode == 0 {
                    // Visual Builder Section
                    UnifiedCardSection(title: "When incoming requests match…") {
                        UnifiedCardGroup {
                            DropdownMenuRow(
                                title: "Field", icon: AppSymbol.headers,
                                selection: field,
                                options: fields.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                            ) { field = $0 }
                                .unifiedCardRow()
                            UnifiedCardDivider()
                            DropdownMenuRow(
                                title: "Operator", icon: AppSymbol.transform,
                                selection: operatorType,
                                options: currentOperators.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                            ) { operatorType = $0 }
                                .unifiedCardRow()
                                .onChange(of: field) { newField in
                                    operatorType = currentOperators.first?.1 ?? "eq"
                                    if newField == "http.request.method",
                                       !["GET", "POST", "PUT", "DELETE", "HEAD"].contains(value) {
                                        value = "GET"
                                    }
                                }

                            UnifiedCardDivider()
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
                                DropdownMenuRow(
                                    title: "Method", icon: AppSymbol.send,
                                    selection: value,
                                    options: ["GET", "POST", "PUT", "DELETE", "HEAD"].map {
                                        FeatureOption(value: $0, verbatim: $0)
                                    }
                                ) { value = $0 }
                                    .unifiedCardRow()
                            } else {
                                LabeledFormField(
                                    title: "Value", text: $value,
                                    keyboard: .asciiCapable, autocapitalization: .never
                                )
                                .autocorrectionDisabled()
                                .focused($focusedField, equals: .value)
                            }
                        }
                    }
                } else {
                    // Raw Expression Section
                    UnifiedCardSection(title: Text("Wirefilter Expression"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            TextEditor(text: $rawExpression)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                                .font(DesignTokens.Typography.footnote.monospaced())
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .focused($focusedField, equals: .rawExpression)
                                .padding(.horizontal, DesignTokens.Spacing.md)
                                .padding(.vertical, DesignTokens.Spacing.md)
                        }
                    }, footer: {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                            FeatureFooter(text: "Write native Cloudflare Ruleset expressions using Wirefilter syntax.")
                            RegexPlanNotice(expression: rawExpression, zoneId: zoneId)
                        }
                    })
                }

                UnifiedCardSection(title: Text("Then…"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Take Action", icon: AppSymbol.waf,
                            selection: action,
                            options: availableActions.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                        ) { action = $0 }
                            .unifiedCardRow()
                    }
                }, footer: { wafActionFooter })

                if action == "skip" {
                    skipOptionsSection
                }

                if editorMode == 0 {
                    UnifiedCardSection(title: "Generated Expression Preview") {
                        UnifiedCardGroup {
                            if finalEffectiveExpression.isEmpty {
                                InlineEmptyRow("No expression configured")
                                    .unifiedCardRow()
                            } else {
                                RuleExpressionText(expression: finalEffectiveExpression)
                                    .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                                    .padding(.vertical, DesignTokens.Spacing.lg)
                            }
                        }
                    }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? LocalizedStringKey("New WAF Rule") : LocalizedStringKey("Edit WAF Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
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
                    .disabled(trimmedName.isEmpty || finalEffectiveExpression.isEmpty || !visualValueIsValid || isSubmitting || !skipSelectionIsValid)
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
}

extension AddWAFRuleView {
    @ViewBuilder
    private func presetButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.impact(.light)
            action()
            // Presets are multi-condition expressions; show them in the raw editor
            // instead of the single-condition visual builder.
            editorMode = 1
        } label: {
            IconListRow(title: Text(title), systemImage: AppSymbol.sparkles)
                .unifiedCardRow()
        }
        .buttonStyle(.plain)
    }

    private var trimmedValue: String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Numeric fields must hold a number in range before Save is enabled.
    private var visualValueIsValid: Bool {
        guard editorMode == 0 else { return true }
        switch field {
        case "ip.geoip.asnum":
            return (Int(trimmedValue) ?? 0) > 0
        case "cf.threat_score":
            guard let score = Int(trimmedValue) else { return false }
            return (0 ... 100).contains(score)
        default:
            return !trimmedValue.isEmpty
        }
    }

    private var generatedVisualExpression: String {
        guard !trimmedValue.isEmpty else { return "" }

        let formattedValue: String
        switch field {
        case "ip.geoip.asnum", "cf.threat_score":
            formattedValue = trimmedValue
        case "ip.src" where operatorType == "in":
            // Wirefilter set syntax: ip.src in {1.1.1.1 2.2.2.0/24}
            let items = trimmedValue
                .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
                .joined(separator: " ")
            formattedValue = "{\(items)}"
        case "ip.src":
            formattedValue = trimmedValue
        case "ip.geoip.country", "http.request.method":
            formattedValue = "\"\(trimmedValue.uppercased())\""
        default:
            let escaped = trimmedValue
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            formattedValue = "\"\(escaped)\""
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
        UnifiedCardSection(title: Text("Skip"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                FeatureToggleRow(
                    title: "All remaining custom rules", icon: AppSymbol.rules,
                    settingId: nil,
                    isOn: $skipRemainingRules.wrappedValue
                ) { $skipRemainingRules.wrappedValue = $0 }
                ForEach(Self.skippablePhases, id: \.1) { title, phase in
                    UnifiedCardDivider()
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
        }, footer: {
            FeatureFooter(text: "Select at least one component to skip.")
        })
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

    private var trimmedName: String {
        ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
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
                description: trimmedName,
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
                description: trimmedName,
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
