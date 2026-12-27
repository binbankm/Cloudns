import SwiftUI

// MARK: - RedirectRulesView

struct RedirectRulesView: View {
    let zoneId: String
    @StateObject private var viewModel = RedirectRulesViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingAddSheet = false
    @State private var ruleToEdit: WAFRule?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteAlert = false

    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.rules.count, limit: CloudflareFeatureCatalog.quota(.singleRedirects, tier: planStore.tier(for: zoneId)))
    }

    var body: some View {
        contentView
            .navigationTitle("Redirect Rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .disabled(quota.isFull)
                    .accessibilityLabel("Add Redirect Rule")
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddRedirectRuleSheetView(zoneId: zoneId, viewModel: viewModel)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $ruleToEdit) { rule in
                AddRedirectRuleSheetView(zoneId: zoneId, viewModel: viewModel, editing: rule)
                    .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Delete Redirect Rule", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
                let ruleName = rule.displayName ?? String(localized: "Untitled Rule")
                Button("Delete '\(ruleName)'", role: .destructive) {
                    Task {
                        if await viewModel.removeRule(zoneId: zoneId, ruleId: rule.id) {
                            ToastManager.shared.showSuccess("Redirect Rule Deleted")
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { rule in
                let ruleName = rule.displayName ?? String(localized: "Untitled Rule")
                Text("Are you sure you want to delete redirect rule '\(ruleName)'?")
            }
            .task {
                await planStore.ensureLoaded(zoneId: zoneId)
                if !viewModel.hasFetchedData {
                    await viewModel.fetchRules(zoneId: zoneId)
                }
            }
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchRules(zoneId: zoneId) }) {
            if let errorMessage = (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Configured Rules (\(viewModel.rules.count))"), trailing: { EmptyView() }, content: {
                    UnifiedCardRows(items: viewModel.rules) { rule in
                        redirectRuleRow(rule)
                            .ruleRowActions(
                                rule: rule,
                                canMoveUp: viewModel.canMove(rule.id, by: -1) && !viewModel.isReordering,
                                canMoveDown: viewModel.canMove(rule.id, by: 1) && !viewModel.isReordering,
                                onEdit: { ruleToEdit = rule },
                                onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } },
                                onDelete: { ruleToDelete = rule; showingDeleteAlert = true }
                            ) {
                                if let url = RedirectRuleForm.targetDescription(of: rule) {
                                    Button {
                                        copyToClipboard(url, toast: "Target URL Copied")
                                    } label: {
                                        Label("Copy Target URL", systemImage: AppSymbol.copy)
                                    }
                                }
                            }
                    }
                }, footer: {
                    if viewModel.rules.count > 1 {
                        FeatureFooter(text: "Rules run from top to bottom. Long-press a rule to move it.")
                    }
                })
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Redirect Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No Redirect Rules",
                systemImage: AppSymbol.redirect,
                description: "Configure URL forwarding and dynamic 301/302 redirects at the Cloudflare edge.",
                actionTitle: "Add Rule",
                action: { showingAddSheet = true }
            ),
            onRetry: {
                Task { await viewModel.fetchRules(zoneId: zoneId) }
            }
        )
    }

    @ViewBuilder
    private func redirectRuleRow(_ rule: WAFRule) -> some View {
        RuleRowView(
            rule: rule,
            icon: AppIcon.redirectRules.symbol,
            onEdit: { ruleToEdit = rule },
            onToggle: {
                HapticManager.selection()
                Task {
                    if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: !rule.enabled) {
                        ToastManager.shared.showSuccess(!rule.enabled ? LocalizedStringKey("Rule Enabled") : LocalizedStringKey("Rule Disabled"))
                    }
                }
            }
        ) {
            if let status = rule.action_parameters?.from_value?.status_code {
                Text(verbatim: "\(status)")
                    .capsuleBadge(.accent)
            }
        } detail: {
            if let url = RedirectRuleForm.targetDescription(of: rule) {
                Label {
                    Text(verbatim: url)
                        .font(DesignTokens.Typography.caption.monospaced())
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: AppSymbol.redirectTarget)
                        .font(DesignTokens.Typography.caption2)
                }
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - AddRedirectRuleSheetView (create and edit)

struct AddRedirectRuleSheetView: View {
    let zoneId: String
    @ObservedObject var viewModel: RedirectRulesViewModel
    /// Rule being edited; `nil` creates a new rule.
    let editingRule: WAFRule?
    @Environment(\.dismiss) private var dismiss

    @State private var ruleDescription = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: ruleDescription),
            String(describing: expression),
            String(describing: targetUrl),
            String(describing: isDynamicTarget),
            String(describing: statusCode),
            String(describing: preserveQueryString)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var expression = ""
    @State private var targetUrl = ""
    /// Dynamic redirects use `target_url.expression` instead of a static `value`.
    @State private var isDynamicTarget = false
    @State private var statusCode = 301
    @State private var preserveQueryString = false
    @State private var isSaving = false

    init(zoneId: String, viewModel: RedirectRulesViewModel, editing rule: WAFRule? = nil) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        self.editingRule = rule
        guard let rule else { return }
        let fromValue = rule.action_parameters?.from_value
        _ruleDescription = State(initialValue: rule.description ?? "")
        _expression = State(initialValue: rule.expression)
        _isDynamicTarget = State(initialValue: fromValue?.target_url?.value == nil && fromValue?.target_url?.expression != nil)
        _targetUrl = State(initialValue: RedirectRuleForm.targetDescription(of: rule) ?? "")
        _statusCode = State(initialValue: fromValue?.status_code ?? 301)
        _preserveQueryString = State(initialValue: fromValue?.preserve_query_string ?? false)
    }

    private var isEditing: Bool { editingRule != nil }

    private var statusCodeOptions: [Int] {
        RedirectRuleForm.statusCodes.contains(statusCode) ? RedirectRuleForm.statusCodes : RedirectRuleForm.statusCodes + [statusCode]
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Rule Description") {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Rule Name", text: $ruleDescription, autocapitalization: .never)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                    }
                }

                UnifiedCardSection(title: Text("Matching Expression"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            RuleExpressionField(
                                expression: $expression,
                                example: "(http.request.uri.path eq \"/old-path\")"
                            )
                            RegexPlanNotice(expression: expression, zoneId: zoneId)
                        }
                        .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Cloudflare wirefilter expression defining which incoming requests trigger redirection.")
                })

                UnifiedCardSection(title: "Redirect Target & Code") {
                    UnifiedCardGroup {
                        // Visible label, like "Status Code" below: a bare
                        // segmented control left the choice unnamed.
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            Text("Target Type")
                                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                            Picker("Target Type", selection: $isDynamicTarget) {
                                Text("Static URL").tag(false)
                                Text("Dynamic Expression").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                        .unifiedCardRow()

                        UnifiedCardDivider()

                        // Stacked label + field: a bare TextEditor showed no
                        // label or placeholder, just a tall blank box, so the
                        // target input looked missing. The field grows with
                        // the URL instead of reserving editor height.
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            Text(isDynamicTarget ? LocalizedStringKey("Target Expression") : LocalizedStringKey("Target URL"))
                                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                            TextField(
                                text: $targetUrl,
                                prompt: Text(verbatim: isDynamicTarget ? "concat(\"https://\", http.host, http.request.uri.path)" : "https://example.com/path"),
                                axis: .vertical
                            ) {
                                Text(isDynamicTarget ? LocalizedStringKey("Target Expression") : LocalizedStringKey("Target URL"))
                            }
                            .lineLimit(1 ... 4)
                            .font(DesignTokens.Typography.footnote.monospaced())
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
                        .unifiedCardRow()

                        UnifiedCardDivider()

                        // Codes only in the segmented control; the meaning is
                        // the caption under it, without repeating the number.
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            Text("Status Code")
                                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                            Picker("Status Code", selection: $statusCode) {
                                ForEach(statusCodeOptions, id: \.self) { code in
                                    Text(verbatim: String(code)).tag(code)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            Text(statusCodeLabel(statusCode))
                                .font(DesignTokens.Typography.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .unifiedCardRow()

                        UnifiedCardDivider()

                        FeatureToggleRow(
                            title: "Preserve Query String", icon: AppSymbol.link,
                            settingId: nil,
                            isOn: $preserveQueryString.wrappedValue
                        ) { $preserveQueryString.wrappedValue = $0 }
                    }
                }

                if let errorMessage = viewModel.errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(isEditing ? LocalizedStringKey("Edit Redirect Rule") : LocalizedStringKey("New Redirect Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? LocalizedStringKey("Save") : LocalizedStringKey("Create")) {
                        Task { await save() }
                    }
                    .fontWeight(DesignTokens.Weight.semibold)
                    .disabled(isFormInvalid || isSaving)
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
            .onAppear { viewModel.errorMessage = nil }
        }
    }

    /// Meaning only: the segmented control above already shows the number,
    /// so repeating it here read as "301 / 301 - …".
    private func statusCodeLabel(_ code: Int) -> LocalizedStringKey {
        switch code {
        case 301: return "Moved Permanently"
        case 302: return "Found (Temporary)"
        case 307: return "Temporary Redirect"
        case 308: return "Permanent Redirect"
        default: return LocalizedStringKey(String(code))
        }
    }

    private var isFormInvalid: Bool {
        if ruleDescription.trimmingCharacters(in: .whitespaces).isEmpty
            || expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || targetUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        guard !isDynamicTarget else { return false }
        let target = targetUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: target), let scheme = url.scheme?.lowercased() else { return true }
        return !((scheme == "https" || scheme == "http") && url.host?.isEmpty == false)
    }

    private func save() async {
        isSaving = true
        let params = RedirectRuleForm.parameters(
            target: targetUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            isDynamic: isDynamicTarget,
            statusCode: statusCode,
            preserveQueryString: preserveQueryString
        )
        let name = ruleDescription.trimmingCharacters(in: .whitespaces)
        let trimmedExpression = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        let success: Bool
        if let rule = editingRule {
            let edit = RuleEdit(
                action: rule.action,
                expression: trimmedExpression,
                description: name,
                enabled: rule.enabled,
                ratelimit: nil,
                actionParameters: params,
                managedActionParameterKeys: ["from_value"]
            )
            success = await viewModel.saveEditedRule(zoneId: zoneId, original: rule, edit: edit)
        } else {
            success = await viewModel.saveNewRule(
                zoneId: zoneId,
                phase: RedirectRulesViewModel.phase,
                action: "redirect",
                expression: trimmedExpression,
                description: name,
                enabled: true,
                actionParameters: params
            )
        }
        isSaving = false
        if success {
            ToastManager.shared.showSuccess(isEditing ? "Redirect Rule Updated" : "Redirect Rule Created")
            dismiss()
        }
    }
}
