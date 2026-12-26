import SwiftUI

// MARK: - AddTransformRuleView

// Apple HIG Compliant Cloudflare Transform Rule Editor (create and edit)

struct AddTransformRuleView: View {
    let zoneId: String
    let initialPhase: String
    @ObservedObject var viewModel: TransformRulesViewModel
    /// Rule being edited; `nil` creates a new rule. Editing keeps the rule in its phase.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var phase: String
    @State private var ruleName = ""
    @State private var expression = "(http.request.uri.path contains \"/\")"

    // URL Rewrite States
    @State private var rewritePath = ""
    @State private var rewriteQuery = ""

    // Header Transform States
    @State private var headerName = ""
    @State private var headerOperation = "set" // "set", "add" or "remove"
    @State private var headerValue = ""

    @State private var isSubmitting = false
    @FocusState private var focusedField: String?

    init(zoneId: String, initialPhase: String = RulesetPhase.urlRewrite, viewModel: TransformRulesViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.initialPhase = initialPhase
        self.viewModel = viewModel
        self.editingRule = rule
        _phase = State(initialValue: initialPhase)
        guard let rule else { return }
        _ruleName = State(initialValue: rule.description ?? "")
        _expression = State(initialValue: rule.expression)
        if let uri = rule.action_parameters?.uri {
            _rewritePath = State(initialValue: uri.path?.value ?? "")
            _rewriteQuery = State(initialValue: uri.query?.value ?? "")
        }
        if let headers = rule.action_parameters?.headers, headers.count == 1, let first = headers.first {
            _headerName = State(initialValue: first.key)
            _headerOperation = State(initialValue: first.value.operation)
            _headerValue = State(initialValue: first.value.value ?? "")
        }
    }

    private var isEditing: Bool { editingRule != nil }

    /// Editing rules with dynamic values or several headers would lose data in this form,
    /// so only name and expression are editable for them.
    private var canEditAction: Bool {
        guard let rule = editingRule else { return true }
        return TransformRuleForm.canEditAction(of: rule, phase: phase)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Rule Type"), footer: isEditing ? FeatureFooter(text: "The type of an existing rule cannot be changed.") : nil) {
                    Picker("Type", selection: $phase) {
                        Text("URL Rewrite").tag(TransformRulesViewModel.urlRewritePhase)
                        Text("Request Header").tag(TransformRulesViewModel.requestHeaderPhase)
                        Text("Response Header").tag(TransformRulesViewModel.responseHeaderPhase)
                    }
                    .selectableMenuValue()
                    .disabled(isEditing)
                }

                Section(header: Text("Rule Details")) {
                    LabeledFormField(
                        title: "Rule Name", text: $ruleName,
                        prompt: String(localized: "e.g. Modify X-Custom-Header"),
                        keyboard: .asciiCapable, autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focusedField, equals: "name")
                    .onSubmit { focusedField = "expression" }
                }

                Section(header: Text("Matching Expression"),
                        footer: FeatureFooter(text: "Cloudflare wirefilter expression defining matching incoming traffic.")) {
                    TextEditor(text: $expression)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: "expression")
                    RegexPlanNotice(expression: expression, zoneId: zoneId)
                }

                if canEditAction {
                    actionSection
                } else {
                    FeatureHintSection(
                        summary:
                        "This rule uses dynamic values or several headers. Only its name and expression can be edited here; the action is kept unchanged."
                    )
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? LocalizedStringKey("Edit Transform Rule") : LocalizedStringKey("New Transform Rule"))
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
                    .disabled(isFormInvalid || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        if phase == TransformRulesViewModel.urlRewritePhase {
            Section(header: Text("URI Path & Query Rewrite"),
                    footer: FeatureFooter(text: "Rewrites incoming URI path and query string before reaching origin server.")) {
                LabeledFormField(
                    title: "Static Path", text: $rewritePath,
                    prompt: String(localized: "e.g. /api/v2"), keyboard: .URL, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: "rewritePath")
                LabeledFormField(title: "Query String (Optional)", text: $rewriteQuery, isTechnical: true)
                    .submitLabel(.done)
                    .focused($focusedField, equals: "rewriteQuery")
            }
        } else {
            Section(
                header: Text("HTTP Header Action"),
                footer: FeatureFooter(
                    text: phase == TransformRulesViewModel.requestHeaderPhase
                        ? LocalizedStringKey("Modifies HTTP request headers sent to the origin.")
                        : LocalizedStringKey("Modifies HTTP response headers returned to the client.")
                )
            ) {
                LabeledFormField(
                    title: "Header Name", text: $headerName,
                    prompt: String(localized: "e.g. X-Frame-Options"),
                    keyboard: .asciiCapable, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: "headerName")

                // `add` exists only for response headers (rules/transform/response-header-modification/reference/parameters).
                Picker("Operation", selection: $headerOperation) {
                    Text("Set Static Value").tag("set")
                    if phase == TransformRulesViewModel.responseHeaderPhase {
                        Text("Add Header").tag("add")
                    }
                    Text("Remove Header").tag("remove")
                }
                .selectableMenuValue()
                .onChange(of: phase) { newPhase in
                    if newPhase != TransformRulesViewModel.responseHeaderPhase && headerOperation == "add" {
                        headerOperation = "set"
                    }
                }

                if headerOperation != "remove" {
                    LabeledFormField(
                        title: "Header Value", text: $headerValue,
                        prompt: String(localized: "e.g. DENY"),
                        keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                    .focused($focusedField, equals: "headerValue")
                }
            }
        }
    }

    private var trimmedExpression: String {
        expression.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFormInvalid: Bool {
        if ruleName.isEmpty || trimmedExpression.isEmpty { return true }
        guard canEditAction else { return false }
        if phase == TransformRulesViewModel.urlRewritePhase {
            return rewritePath.isEmpty && rewriteQuery.isEmpty
        }
        if headerName.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        return headerOperation != "remove" && headerValue.isEmpty
    }

    private var formParameters: ActionParameters {
        if phase == TransformRulesViewModel.urlRewritePhase {
            return TransformRuleForm.rewriteParameters(path: rewritePath, query: rewriteQuery.isEmpty ? nil : rewriteQuery)
        }
        return TransformRuleForm.headerParameters(
            name: headerName.trimmingCharacters(in: .whitespaces),
            operation: headerOperation,
            value: headerOperation == "remove" ? nil : headerValue
        )
    }

    private func submitRule() async {
        isSubmitting = true

        let success: Bool
        if let rule = editingRule {
            let managedKeys: Set<String> = phase == TransformRulesViewModel.urlRewritePhase ? ["uri"] : ["headers"]
            let edit = RuleEdit(
                action: rule.action,
                expression: trimmedExpression,
                description: ruleName,
                enabled: rule.enabled,
                ratelimit: nil,
                actionParameters: canEditAction ? formParameters : nil,
                managedActionParameterKeys: canEditAction ? managedKeys : []
            )
            success = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else if phase == TransformRulesViewModel.urlRewritePhase {
            success = await viewModel.createRewriteRule(
                expression: trimmedExpression,
                description: ruleName,
                enabled: true,
                rewritePath: rewritePath,
                rewriteQuery: rewriteQuery.isEmpty ? nil : rewriteQuery
            )
        } else {
            success = await viewModel.createHeaderRule(
                phase: phase,
                expression: trimmedExpression,
                description: ruleName,
                enabled: true,
                headerName: headerName.trimmingCharacters(in: .whitespaces),
                operation: headerOperation,
                value: headerOperation == "remove" ? nil : headerValue
            )
        }

        isSubmitting = false
        if success {
            ToastManager.shared.showSuccess(isEditing ? "Transform Rule Updated" : "Transform Rule Created")
            dismiss()
        }
    }
}
