import SwiftUI

// MARK: - RedirectRulesView

// Apple HIG Compliant Cloudflare Redirect Rules (301/302/307/308 Edge URL Forwarding)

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
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .disabled(quota.isFull)
                    .accessibilityLabel("Add Redirect Rule")
                }
            }
            .ruleReorderToolbar(ruleCount: viewModel.rules.count, isDisabled: viewModel.isReordering)
            .sheet(isPresented: $showingAddSheet) {
                AddRedirectRuleSheetView(zoneId: zoneId, viewModel: viewModel)
            }
            .sheet(item: $ruleToEdit) { rule in
                AddRedirectRuleSheetView(zoneId: zoneId, viewModel: viewModel, editing: rule)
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
            .refreshable {
                await viewModel.fetchRules(zoneId: zoneId)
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
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.rules.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.rules.isEmpty {
                Section(header: Text("Configured Rules (\(viewModel.rules.count))"), footer: RuleOrderFooter(ruleCount: viewModel.rules.count)) {
                    ForEach(viewModel.rules) { rule in
                        redirectRuleRow(rule)
                            .contentShape(Rectangle())
                            .onTapGesture { ruleToEdit = rule }
                            .contextMenu { contextMenuItems(for: rule) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    ruleToDelete = rule
                                    showingDeleteAlert = true
                                    HapticManager.impact(.medium)
                                }
                            }
                            .swipeActions(edge: .leading) {
                                RuleEditSwipeButton { ruleToEdit = rule }
                            }
                    }
                    .onMove { source, destination in
                        Task { await viewModel.moveRules(zoneId: zoneId, from: source, to: destination) }
                    }
                    .moveDisabled(viewModel.isReordering)
                }
            }
        }
        .listStyle(.insetGrouped)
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
    private func contextMenuItems(for rule: WAFRule) -> some View {
        RuleOrderMenuItems(
            canMoveUp: viewModel.canMove(rule.id, by: -1),
            canMoveDown: viewModel.canMove(rule.id, by: 1),
            onEdit: { ruleToEdit = rule },
            onMove: { offset in Task { await viewModel.moveRule(zoneId: zoneId, ruleId: rule.id, by: offset) } }
        )

        Divider()

        if let url = RedirectRuleForm.targetDescription(of: rule) {
            Button {
                copyToClipboard(url, toast: "Target URL Copied")
            } label: {
                Label("Copy Target URL", systemImage: AppSymbol.copy)
            }
        }

        Button {
            copyToClipboard(rule.expression, toast: "Expression Copied")
        } label: {
            Label("Copy Expression", systemImage: AppSymbol.copy)
        }

        Divider()

        Button(role: .destructive) {
            ruleToDelete = rule
            showingDeleteAlert = true
            HapticManager.impact(.medium)
        } label: {
            Label("Delete Rule", systemImage: AppSymbol.delete)
        }
    }

    @ViewBuilder
    private func redirectRuleRow(_ rule: WAFRule) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                IconListRow(
                    title: rule.displayName.map { Text(verbatim: $0) } ?? Text("Untitled Rule"),
                    systemImage: AppIcon.redirectRules.symbol,
                    isActive: rule.enabled
                ) {
                    if let status = rule.action_parameters?.from_value?.status_code {
                        Text(verbatim: "\(status)")
                            .capsuleBadge(.accent)
                    }
                }

                Toggle(isOn: Binding(
                    get: { rule.enabled },
                    set: { newValue in
                        HapticManager.selection()
                        Task {
                            if await viewModel.setEnabled(zoneId: zoneId, rule: rule, enabled: newValue) {
                                ToastManager.shared.showSuccess(newValue ? LocalizedStringKey("Rule Enabled") : LocalizedStringKey("Rule Disabled"))
                            }
                        }
                    }
                )) {}
                    .labelsHidden()
                    .accessibilityLabel("Enabled")
            }

            if let url = RedirectRuleForm.targetDescription(of: rule) {
                Label {
                    Text(verbatim: url)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                } icon: {
                    Image(systemName: AppSymbol.redirectTarget)
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }

            RuleExpressionText(expression: rule.expression)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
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
    @State private var expression = "http.request.uri.path eq \"/old-path\""
    @State private var targetUrl = "https://example.com/new-path"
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
            Form {
                Section("Rule Description") {
                    LabeledFormField(title: "Rule Name", text: $ruleDescription, autocapitalization: .never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                }

                Section {
                    TextEditor(text: $expression)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    RegexPlanNotice(expression: expression, zoneId: zoneId)
                } header: {
                    Text("Matching Expression")
                } footer: {
                    FeatureFooter(text: "Cloudflare wirefilter expression defining which incoming requests trigger redirection.")
                }

                Section {
                    Picker("Target Type", selection: $isDynamicTarget) {
                        Text("Static URL").tag(false)
                        Text("Dynamic Expression").tag(true)
                    }
                    .pickerStyle(.segmented)

                    TextEditor(text: $targetUrl)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel(isDynamicTarget ? Text("Target Expression") : Text("Target URL"))

                    Picker(selection: $statusCode) {
                        ForEach(statusCodeOptions, id: \.self) { code in
                            Text(statusCodeLabel(code)).tag(code)
                        }
                    } label: {
                        FeatureRowLabel(title: "Status Code", icon: AppSymbol.number)
                    }
                    .selectableMenuValue()

                    FeatureToggleRow(
                        title: "Preserve Query String", icon: AppSymbol.link,
                        settingId: nil,
                        isOn: $preserveQueryString.wrappedValue
                    ) { $preserveQueryString.wrappedValue = $0 }
                } header: {
                    Text("Redirect Target & Code")
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isEditing ? LocalizedStringKey("Edit Redirect Rule") : LocalizedStringKey("New Redirect Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? LocalizedStringKey("Save") : LocalizedStringKey("Create")) {
                        Task { await save() }
                    }
                    .fontWeight(.semibold)
                    .disabled(isFormInvalid || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func statusCodeLabel(_ code: Int) -> LocalizedStringKey {
        switch code {
        case 301: return "301 - Moved Permanently"
        case 302: return "302 - Found (Temporary)"
        case 307: return "307 - Temporary Redirect"
        case 308: return "308 - Permanent Redirect"
        default: return LocalizedStringKey(String(code))
        }
    }

    private var isFormInvalid: Bool {
        ruleDescription.trimmingCharacters(in: .whitespaces).isEmpty
            || expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || targetUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() async {
        isSaving = true
        let params = RedirectRuleForm.parameters(
            target: targetUrl,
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
