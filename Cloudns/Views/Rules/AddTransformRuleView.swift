import SwiftUI

// MARK: - AddTransformRuleView

struct AddTransformRuleView: View {
    let zoneId: String
    /// The rule type, chosen by the list page's segmented control and fixed
    /// for this sheet: shown in the title, never re-picked here.
    let phase: String
    @ObservedObject var viewModel: TransformRulesViewModel
    /// Rule being edited; `nil` creates a new rule. Editing keeps the rule in its phase.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: ruleName),
            String(describing: expression),
            String(describing: rewritePath),
            String(describing: rewriteQuery),
            String(describing: headerName),
            String(describing: headerOperation),
            String(describing: headerValue)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var ruleName = ""
    /// Empty for a new rule; the example is the field's placeholder.
    @State private var expression = ""

    // URL Rewrite States
    @State private var rewritePath = ""
    @State private var rewriteQuery = ""

    // Header Transform States
    @State private var headerName = ""
    @State private var headerOperation = "set" // "set", "add" or "remove"
    @State private var headerValue = ""

    @State private var isSubmitting = false
    @FocusState private var focusedField: String?

    init(zoneId: String, phase: String = RulesetPhase.urlRewrite, viewModel: TransformRulesViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.phase = phase
        self.viewModel = viewModel
        self.editingRule = rule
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

    /// Read-only type in the title ("New URL Rewrite Rule", "Edit Request
    /// Header Rule", …): the phase cannot change in this sheet, so the title
    /// is where it is stated.
    private var sheetTitle: LocalizedStringKey {
        switch (phase, isEditing) {
        case (TransformRulesViewModel.urlRewritePhase, false): return "New URL Rewrite Rule"
        case (TransformRulesViewModel.urlRewritePhase, true): return "Edit URL Rewrite Rule"
        case (TransformRulesViewModel.requestHeaderPhase, false): return "New Request Header Rule"
        case (TransformRulesViewModel.requestHeaderPhase, true): return "Edit Request Header Rule"
        case (TransformRulesViewModel.responseHeaderPhase, false): return "New Response Header Rule"
        case (TransformRulesViewModel.responseHeaderPhase, true): return "Edit Response Header Rule"
        default: return isEditing ? "Edit Transform Rule" : "New Transform Rule"
        }
    }

    /// Editing rules with dynamic values or several headers would lose data in this form,
    /// so only name and expression are editable for them.
    private var canEditAction: Bool {
        guard let rule = editingRule else { return true }
        return TransformRuleForm.canEditAction(of: rule, phase: phase)
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                // No rule-type picker here: the list page's segmented control
                // already chose the phase, and this sheet inherits it. Showing
                // the same choice again was duplicate selection.
                UnifiedCardSection(title: "Rule Details") {
                    UnifiedCardGroup {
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
                }

                UnifiedCardSection(title: Text("Matching Expression"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            RuleExpressionField(
                                expression: $expression,
                                example: "(http.request.uri.path contains \"/\")"
                            )
                            .focused($focusedField, equals: "expression")
                            RegexPlanNotice(expression: expression, zoneId: zoneId)
                        }
                        .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Cloudflare wirefilter expression defining matching incoming traffic.")
                })

                if canEditAction {
                    actionSection
                } else {
                    FeatureHintSection(
                        summary:
                        "This rule uses dynamic values or several headers. Only its name and expression can be edited here; the action is kept unchanged."
                    )
                }

                if let errorMessage = viewModel.errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(sheetTitle)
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
                    .disabled(isFormInvalid || isSubmitting)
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

    @ViewBuilder
    private var actionSection: some View {
        if phase == TransformRulesViewModel.urlRewritePhase {
            UnifiedCardSection(title: Text("URI Path & Query Rewrite"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Static Path", text: $rewritePath,
                        prompt: String(localized: "e.g. /api/v2"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: "rewritePath")
                    UnifiedCardDivider()
                    LabeledFormField(title: "Query String (Optional)", text: $rewriteQuery, isTechnical: true)
                        .submitLabel(.done)
                        .focused($focusedField, equals: "rewriteQuery")
                }
            }, footer: {
                FeatureFooter(text: "Rewrites incoming URI path and query string before reaching origin server.")
            })
        } else {
            UnifiedCardSection(title: Text("HTTP Header Action"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Header Name", text: $headerName,
                        prompt: String(localized: "e.g. X-Frame-Options"),
                        keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: "headerName")

                    UnifiedCardDivider()

                    // `add` exists only for response headers (rules/transform/response-header-modification/reference/parameters).
                    DropdownMenuRow(
                        title: "Operation", icon: AppSymbol.transform,
                        selection: headerOperation,
                        options: [FeatureOption(value: "set", title: "Set Static Value")]
                            + (phase == TransformRulesViewModel.responseHeaderPhase
                                ? [FeatureOption(value: "add", title: "Add Header")] : [])
                            + [FeatureOption(value: "remove", title: "Remove Header")]
                    ) { headerOperation = $0 }
                        .unifiedCardRow()

                    if headerOperation != "remove" {
                        UnifiedCardDivider()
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
            }, footer: {
                FeatureFooter(
                    text: phase == TransformRulesViewModel.requestHeaderPhase
                        ? LocalizedStringKey("Modifies HTTP request headers sent to the origin.")
                        : LocalizedStringKey("Modifies HTTP response headers returned to the client.")
                )
            })
        }
    }

    private var trimmedExpression: String {
        expression.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedName: String {
        ruleName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFormInvalid: Bool {
        if trimmedName.isEmpty || trimmedExpression.isEmpty { return true }
        guard canEditAction else { return false }
        if phase == TransformRulesViewModel.urlRewritePhase {
            let path = rewritePath.trimmingCharacters(in: .whitespaces)
            if !path.isEmpty && !path.hasPrefix("/") { return true }
            return path.isEmpty
                && rewriteQuery.trimmingCharacters(in: .whitespaces).isEmpty
        }
        if headerName.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        return headerOperation != "remove"
            && headerValue.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var formParameters: ActionParameters {
        if phase == TransformRulesViewModel.urlRewritePhase {
            let query = rewriteQuery.trimmingCharacters(in: .whitespaces)
            return TransformRuleForm.rewriteParameters(
                path: rewritePath.trimmingCharacters(in: .whitespaces),
                query: query.isEmpty ? nil : query
            )
        }
        return TransformRuleForm.headerParameters(
            name: headerName.trimmingCharacters(in: .whitespaces),
            operation: headerOperation,
            value: headerOperation == "remove" ? nil : headerValue.trimmingCharacters(in: .whitespaces)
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
                description: trimmedName,
                enabled: rule.enabled,
                ratelimit: nil,
                actionParameters: canEditAction ? formParameters : nil,
                managedActionParameterKeys: canEditAction ? managedKeys : []
            )
            success = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else if phase == TransformRulesViewModel.urlRewritePhase {
            let query = rewriteQuery.trimmingCharacters(in: .whitespaces)
            success = await viewModel.createRewriteRule(
                expression: trimmedExpression,
                description: trimmedName,
                enabled: true,
                rewritePath: rewritePath.trimmingCharacters(in: .whitespaces),
                rewriteQuery: query.isEmpty ? nil : query
            )
        } else {
            success = await viewModel.createHeaderRule(
                phase: phase,
                expression: trimmedExpression,
                description: trimmedName,
                enabled: true,
                headerName: headerName.trimmingCharacters(in: .whitespaces),
                operation: headerOperation,
                value: headerOperation == "remove" ? nil : headerValue.trimmingCharacters(in: .whitespaces)
            )
        }

        isSubmitting = false
        if success {
            ToastManager.shared.showSuccess(isEditing ? "Transform Rule Updated" : "Transform Rule Created")
            dismiss()
        }
    }
}
