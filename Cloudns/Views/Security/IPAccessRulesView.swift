import SwiftUI

// MARK: - IPAccessRulesView

// Apple HIG Compliant IP Access Rules Management

struct IPAccessRulesView: View {
    @Environment(\.themeAccent) private var themeAccent
    let zoneId: String

    @StateObject private var viewModel = IPAccessRulesViewModel()
    @State private var showingAddRule = false
    @State private var ruleToDelete: IPAccessRule?
    @State private var showingDeleteConfirm = false
    @State private var ruleToEdit: IPAccessRule?

    var body: some View {
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if !viewModel.rules.isEmpty {
                Section {
                    ForEach(viewModel.rules) { rule in
                        IPAccessRuleRowView(rule: rule)
                            .contentShape(Rectangle())
                            .onTapGesture { ruleToEdit = rule }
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    ruleToDelete = rule
                                    showingDeleteConfirm = true
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    ruleToEdit = rule
                                } label: {
                                    Label("Edit", systemImage: AppSymbol.edit)
                                }
                                .tint(themeAccent)
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await viewModel.fetchRules(zoneId: zoneId)
        }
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

    private var subtitle: String {
        let target = rule.configuration.target.uppercased().replacingOccurrences(of: "_", with: " ")
        guard let notes = rule.notes, !notes.isEmpty else { return target }
        return "\(target) • \(notes)"
    }

    var body: some View {
        IconListRow(
            title: Text(verbatim: rule.configuration.value),
            subtitle: Text(verbatim: subtitle),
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
        return !value.isEmpty || !notes.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Target")) {
                    Picker("Target Type", selection: $target) {
                        Text("IP Address").tag("ip")
                        Text("IP Range").tag("ip_range")
                        Text("Country").tag("country")
                        Text("ASN").tag("asn")
                    }
                    .selectableMenuValue()
                    .disabled(editingRule != nil)
                    .onChange(of: target) { _ in
                        if !availableModes.contains(mode) {
                            mode = availableModes.first ?? "managed_challenge"
                        }
                    }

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

                Section(header: Text("Action"), footer: countryBlockFooter) {
                    Picker("Action", selection: $mode) {
                        ForEach(availableModes, id: \.self) { value in
                            Text(modeTitle(value)).tag(value)
                        }
                    }
                    .selectableMenuValue()
                }

                Section {
                    LabeledFormField(
                        title: "Notes (Optional)", text: $notes,
                        prompt: String(localized: "Reason for this rule"), autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedField, equals: .notes)
                    .onSubmit { focusedField = nil }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editingRule == nil ? Text("Add Rule") : Text("Edit Rule"))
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
                                value: value,
                                notes: notes
                            )
                            if success {
                                ToastManager.shared.showSuccess("IP Rule Added")
                                isPresented = false
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(value.isEmpty || viewModel.isCreating || (editingRule != nil && !hasChanges))
                }
            }
            .interactiveDismissDisabled(hasChanges && !viewModel.isCreating)
            .savingOverlay(isPresented: viewModel.isCreating)
            .confirmationDialog("Discard Rule?", isPresented: $showingDiscardAlert, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { isPresented = false }
                Button("Keep Editing", role: .cancel) {}
            }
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
