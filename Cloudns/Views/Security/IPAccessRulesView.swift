import SwiftUI

// MARK: - IPAccessRulesView

// Apple HIG Compliant IP Access Rules Management

struct IPAccessRulesView: View {
    let zoneId: String

    @StateObject private var viewModel = IPAccessRulesViewModel()
    @State private var showingAddRule = false
    @State private var ruleToDelete: IPAccessRule?
    @State private var showingDeleteConfirm = false
    @State private var ruleToEdit: IPAccessRule?
    @State private var searchText = ""

    /// Rules matching the search field (target value, mode, or notes); all rules when empty.
    private var filteredRules: [IPAccessRule] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return viewModel.rules }
        return viewModel.rules.filter { rule in
            [rule.configuration.value, rule.configuration.target, rule.mode, rule.notes ?? ""]
                .contains { $0.localizedStandardContains(query) }
        }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchRules(zoneId: zoneId) }) {
            PlanAwareErrorSection(message: (viewModel.rules.isEmpty) ? nil : viewModel.errorMessage)

            if !filteredRules.isEmpty {
                UnifiedCardGroup {
                    ForEach(Array(filteredRules.enumerated()), id: \.element.id) { index, rule in
                        Button { ruleToEdit = rule } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                IPAccessRuleRowView(rule: rule)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                ruleToEdit = rule
                            } label: {
                                Label("Edit Rule", systemImage: AppSymbol.edit)
                            }

                            Button {
                                copyToClipboard(rule.configuration.value, toast: "Target Copied")
                            } label: {
                                Label("Copy Target", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                ruleToDelete = rule
                                showingDeleteConfirm = true
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete Rule")) {
                            ruleToDelete = rule
                            showingDeleteConfirm = true
                        }
                        if index < filteredRules.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search Rules"
        )
        .navigationTitle("IP Access Rules")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading IP Access Rules…",
            error: viewModel.rules.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty,
            empty: EmptyStateConfig(
                title: "No IP Access Rules",
                systemImage: AppSymbol.ipAccess,
                description: """
                You haven't created any IP access rules yet. \
                Add a rule to block or challenge specific IPs or countries.
                """,
                actionTitle: "Add IP Rule",
                action: { showingAddRule = true }
            ),
            searchQuery: !viewModel.rules.isEmpty && filteredRules.isEmpty ? searchText : nil,
            onRetry: { Task { await viewModel.fetchRules(zoneId: zoneId) } }
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: {
                    showingAddRule = true
                }) {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add IP Rule")
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingAddRule) {
            AddIPAccessRuleView(zoneId: zoneId, viewModel: viewModel, isPresented: $showingAddRule)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddIPAccessRuleView(
                zoneId: zoneId,
                viewModel: viewModel,
                isPresented: Binding(get: { ruleToEdit != nil }, set: { if !$0 { ruleToEdit = nil } }),
                editingRule: rule
            )
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete IP Access Rule",
            isPresented: $showingDeleteConfirm,
            titleVisibility: .visible
        ) {
            if let rule = ruleToDelete {
                Button("Delete Rule", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteRule(zoneId: zoneId, ruleId: rule.id) }) {
                            ToastManager.shared.showSuccess("IP Rule Deleted")
                            HapticManager.notification(.success)
                        }
                        ruleToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                ruleToDelete = nil
            }
        } message: {
            if let rule = ruleToDelete {
                Text("Are you sure you want to delete the \(rule.mode.uppercased()) rule for \(rule.configuration.value)?")
            }
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchRules(zoneId: zoneId)
            }
        }
    }
}

// MARK: - IPAccessRuleRowView (Inlined & Cohesive)

struct IPAccessRuleRowView: View {
    let rule: IPAccessRule

    private var subtitle: Text {
        let target: LocalizedStringKey
        switch rule.configuration.target {
        case "ip": target = "IP Address"
        case "ip_range": target = "IP Range"
        case "country": target = "Country"
        case "asn": target = "ASN"
        default: target = LocalizedStringKey(rule.configuration.target)
        }
        guard let notes = rule.notes, !notes.isEmpty else { return Text(target) }
        return Text(target) + Text(verbatim: " • \(notes)")
    }

    var body: some View {
        IconListRow(
            title: Text(verbatim: rule.configuration.value),
            subtitle: subtitle,
            systemImage: AppSymbol.ipAccess
        ) {
            APIValueLabel.text(rule.mode)
                .capsuleBadge(toneForMode(rule.mode))
        }
    }

    private func toneForMode(_ mode: String) -> BadgeTone {
        switch mode {
        case "block": return .error
        case "challenge", "js_challenge", "managed_challenge": return .warning
        case "whitelist": return .success
        default: return .accent
        }
    }
}

// MARK: - AddIPAccessRuleView (Inlined & Cohesive)

struct AddIPAccessRuleView: View {
    let zoneId: String
    @ObservedObject var viewModel: IPAccessRulesViewModel
    @Binding var isPresented: Bool
    /// When set, the sheet edits this rule: only the action and notes can change (target and value stay as created).
    let editingRule: IPAccessRule?

    @State private var target: String
    @State private var value: String
    @State private var mode: String
    @State private var notes: String
    @State private var showingDiscardAlert = false
    @ObservedObject private var planStore = ZonePlanStore.shared

    enum Field { case value, notes }
    @FocusState private var focusedField: Field?

    init(zoneId: String, viewModel: IPAccessRulesViewModel, isPresented: Binding<Bool>, editingRule: IPAccessRule? = nil) {
        self.zoneId = zoneId
        self.viewModel = viewModel
        _isPresented = isPresented
        self.editingRule = editingRule
        _target = State(initialValue: editingRule?.configuration.target ?? "ip")
        _value = State(initialValue: editingRule?.configuration.value ?? "")
        _mode = State(initialValue: editingRule?.mode ?? "block")
        _notes = State(initialValue: editingRule?.notes ?? "")
    }

    private var hasChanges: Bool {
        if let editingRule {
            return mode != editingRule.mode || notes != (editingRule.notes ?? "")
        }
        return !value.isEmpty || !notes.isEmpty || target != "ip" || mode != "block"
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                PlanAwareErrorSection(message: viewModel.errorMessage)
                UnifiedCardSection(title: "Target") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Target Type", icon: AppSymbol.target,
                            selection: target,
                            options: [
                                FeatureOption(value: "ip", title: "IP Address"),
                                FeatureOption(value: "ip_range", title: "IP Range"),
                                FeatureOption(value: "country", title: "Country"),
                                FeatureOption(value: "asn", title: "ASN")
                            ],
                            isDisabled: editingRule != nil
                        ) { target = $0 }
                            .unifiedCardRow()
                            .disabled(editingRule != nil)
                            .onChange(of: target) { _ in
                                if !availableModes.contains(mode) {
                                    mode = availableModes.first ?? "managed_challenge"
                                }
                            }

                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Value", text: $value,
                            prompt: target == "country" ? String(localized: "e.g. US, CN, GB")
                                : (target == "asn" ? String(localized: "e.g. AS12345") : String(localized: "e.g. 192.168.1.1")),
                            keyboard: target == "asn" ? .numberPad : .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.next)
                        .focused($focusedField, equals: .value)
                        .onSubmit { focusedField = .notes }
                        .disabled(editingRule != nil)
                    }
                }

                UnifiedCardSection(title: Text("Action"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        if target == "country" {
                            // The Enterprise gate is on blocking by country,
                            // so its badge sits with the action choice.
                            IconListRow(
                                title: Text("Block by Country"),
                                systemImage: AppSymbol.location
                            ) {
                                PlanBadge(feature: .ipAccessCountryBlock, zoneId: zoneId)
                            }
                            .unifiedCardRow()
                            UnifiedCardDivider()
                        }
                        DropdownMenuRow(
                            title: "Action", icon: AppSymbol.shield,
                            selection: mode,
                            options: availableModes.map { FeatureOption(value: $0, title: modeTitle($0)) }
                        ) { mode = $0 }
                            .unifiedCardRow()
                    }
                }, footer: { countryBlockFooter })

                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Notes", text: $notes,
                        prompt: String(localized: "Reason for this rule"), autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedField, equals: .notes)
                    .onSubmit { focusedField = nil }
                }
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? Text("Add Rule") : Text("Edit Rule"))
            .onAppear { viewModel.errorMessage = nil }
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges {
                            showingDiscardAlert = true
                        } else {
                            isPresented = false
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingRule == nil ? LocalizedStringKey("Add") : LocalizedStringKey("Save")) {
                        HapticManager.impact(.medium)
                        Task {
                            if let editingRule {
                                let saved = await viewModel.updateRule(zoneId: zoneId, rule: editingRule, mode: mode, notes: notes)
                                if saved {
                                    ToastManager.shared.showSuccess("IP Rule Updated")
                                    isPresented = false
                                }
                                return
                            }
                            let success = await viewModel.createRule(
                                zoneId: zoneId,
                                mode: mode,
                                target: target,
                                value: target == "country"
                                    ? value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                    : value.trimmingCharacters(in: .whitespacesAndNewlines),
                                notes: notes
                            )
                            if success {
                                ToastManager.shared.showSuccess("IP Rule Added")
                                isPresented = false
                            }
                        }
                    }
                    .fontWeight(DesignTokens.Weight.semibold)
                    .disabled(!isValidValue || viewModel.isCreating || (editingRule != nil && !hasChanges))
                }
            }
            .interactiveDismissDisabled(hasChanges || viewModel.isCreating)
            .savingOverlay(isPresented: viewModel.isCreating)
            .confirmationDialog("Discard Rule?", isPresented: $showingDiscardAlert, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { isPresented = false }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    /// Shape check per target so an obvious typo fails here, not at the API.
    private var isValidValue: Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return false }
        switch target {
        case "country": return trimmed.count == 2 && trimmed.allSatisfy { $0.isLetter }
        case "asn":
            let digits = trimmed.uppercased().hasPrefix("AS") ? String(trimmed.dropFirst(2)) : trimmed
            return !digits.isEmpty && digits.allSatisfy { $0.isNumber }
        case "ip_range": return trimmed.contains("/")
        default: return trimmed.contains(".") || trimmed.contains(":")
        }
    }

    // MARK: Plan limits

    private static let allModes = ["block", "managed_challenge", "js_challenge", "challenge", "whitelist"]

    /// Only Block on a country target is restricted ("Block by country is only available on Enterprise plans",
    /// waf/tools/ip-access-rules, updated 2026-08-14). Allow and challenge stay available on every plan.
    private var availableModes: [String] {
        CloudflareFeatureCatalog.allowedIPAccessModes(Self.allModes, target: target, tier: planStore.tier(for: zoneId))
    }

    private func modeTitle(_ value: String) -> LocalizedStringKey {
        switch value {
        case "block": return "Block"
        case "managed_challenge": return "Managed Challenge"
        case "js_challenge": return "JS Challenge"
        case "challenge": return "Legacy CAPTCHA"
        case "whitelist": return "Allow"
        default: return LocalizedStringKey(value)
        }
    }

    @ViewBuilder
    private var countryBlockFooter: some View {
        let tier = planStore.tier(for: zoneId)
        if target == "country" && CloudflareFeatureCatalog.isBlocked(.ipAccessCountryBlock, tier: tier) {
            FeatureFooter(
                text: """
                Blocking by country is only available on Enterprise plans (current plan: \(tier.displayName)). Allow \
                and challenge still work; to block countries use a WAF custom rule.
                """
            )
        } else if target == "country" && !tier.isKnown {
            FeatureFooter(text: "Blocking by country is Enterprise-only per Cloudflare docs. Plan unknown, so Cloudflare decides.")
        }
    }
}
