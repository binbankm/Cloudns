import Foundation
import SwiftUI

// MARK: - GatewayRulesView

// Apple HIG Compliant Cloudflare Zero Trust Gateway Security Policies (DNS/HTTP)

struct GatewayRulesView: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    @StateObject private var viewModel: GatewayRulesViewModel
    @State private var ruleToDelete: GatewayRule?
    @State private var showingDeleteAlert = false
    @State private var showingAddSheet = false
    @State private var ruleToEdit: GatewayRule?

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: GatewayRulesViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "DNS, HTTP & Network firewall policies")
            if !viewModel.filteredRules.isEmpty {
                Section("Security Rules (\(viewModel.filteredRules.count))") {
                    ForEach(viewModel.filteredRules) { rule in
                        ruleRow(rule)
                            .contentShape(Rectangle())
                            .onTapGesture { ruleToEdit = rule }
                            .contextMenu {
                                Button {
                                    ruleToEdit = rule
                                } label: {
                                    Label("Edit Rule", systemImage: AppSymbol.edit)
                                }

                                Button {
                                    copyToClipboard(rule.name, toast: "Rule Name Copied")
                                } label: {
                                    Label("Copy Rule Name", systemImage: AppSymbol.copy)
                                }

                                if let traffic = rule.traffic, !traffic.isEmpty {
                                    Button {
                                        copyToClipboard(traffic, toast: "Traffic Expression Copied")
                                    } label: {
                                        Label("Copy Traffic Expression", systemImage: AppSymbol.copy)
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    ruleToDelete = rule
                                    showingDeleteAlert = true
                                } label: {
                                    Label("Delete Rule", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    ruleToDelete = rule
                                    showingDeleteAlert = true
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
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Gateway Rules…",
            isEmpty: viewModel.hasFetchedData && viewModel.rules.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Gateway Rules",
            emptySystemImage: AppIcon.gatewayRules.symbol,
            emptyDescription: "No Zero Trust Gateway DNS/HTTP policies configured.",
            emptyActionTitle: "Add Rule",
            emptyAction: { showingAddSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.rules.isEmpty && viewModel.filteredRules.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.rules.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchRules() } }
        )
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Rules"
        )
        .navigationTitle("Gateway Rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Gateway Rule")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddGatewayRuleSheetView(viewModel: viewModel)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddGatewayRuleSheetView(viewModel: viewModel, editingRule: rule)
        }
        .confirmationDialog("Delete Rule", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
            Button("Delete '\(rule.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteRule(id: rule.id) }) {
                        ToastManager.shared.showSuccess("Gateway Rule Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { rule in
            Text("Are you sure you want to delete '\(rule.name)'?")
        }
        .refreshable {
            await viewModel.fetchRules()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchRules()
            }
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: GatewayRule) -> some View {
        IconListRow(
            title: Text(verbatim: rule.name),
            subtitle: trafficText(rule),
            systemImage: rule.enabled ? AppSymbol.shield : AppSymbol.attackOff,
            isActive: rule.enabled
        ) {
            APIValueLabel.text(rule.action)
                .capsuleBadge(actionTone(rule.action))
        }
    }

    private func trafficText(_ rule: GatewayRule) -> Text? {
        guard let traffic = rule.traffic, !traffic.isEmpty else { return nil }
        return Text(verbatim: traffic)
    }

    private func actionTone(_ action: String) -> BadgeTone {
        switch action.lowercased() {
        case "block": return .error
        case "allow": return .success
        default: return .neutral
        }
    }
}

// MARK: - AddGatewayRuleSheetView (Inlined & Cohesive)

struct AddGatewayRuleSheetView: View {
    @ObservedObject var viewModel: GatewayRulesViewModel
    /// When set, the sheet edits this rule instead of creating one.
    let editingRule: GatewayRule?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var ruleDescription: String
    @State private var isEnabled: Bool
    @State private var action: String
    @State private var traffic: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    private static let baseActions = ["block", "allow", "isolate"]

    /// Includes the rule's current action (e.g. `override`, `safesearch`) so editing never forces a change.
    private var actions: [String] {
        if let current = editingRule?.action, !Self.baseActions.contains(current) {
            return Self.baseActions + [current]
        }
        return Self.baseActions
    }

    init(viewModel: GatewayRulesViewModel, editingRule: GatewayRule? = nil) {
        self.viewModel = viewModel
        self.editingRule = editingRule
        _name = State(initialValue: editingRule?.name ?? "")
        _ruleDescription = State(initialValue: editingRule?.description ?? "")
        _isEnabled = State(initialValue: editingRule?.enabled ?? true)
        _action = State(initialValue: editingRule?.action ?? "block")
        _traffic = State(initialValue: editingRule?.traffic ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Rule Details") {
                    LabeledFormField(title: "Rule Name", icon: AppSymbol.edit, text: $name, prompt: "Block Malware")

                    Picker(selection: $action) {
                        ForEach(actions, id: \.self) { act in
                            Text(LocalizedStringKey(act.capitalized)).tag(act)
                        }
                    } label: {
                        FeatureRowLabel(title: "Action", icon: AppSymbol.shield)
                    }
                    .selectableMenuValue()

                    if editingRule != nil {
                        LabeledFormField(title: "Description (Optional)", icon: AppSymbol.info, text: $ruleDescription)
                        FeatureToggleRow(title: "Enable", icon: AppSymbol.shield, settingId: nil, isOn: isEnabled) {
                            isEnabled = $0
                        }
                    }
                }

                Section {
                    LabeledFormField(
                        title: "Traffic Expression", text: $traffic,
                        prompt: "dns.fqdn == \"malicious.com\"", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    if let editingRule, editingRule.action != action {
                        FeatureFooter(
                            text: "Wirefilter expression matching network traffic. Changing the action clears settings that only apply to the old action."
                        )
                    } else {
                        FeatureFooter(text: "Wirefilter expression matching network traffic.")
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? Text("New Gateway Rule") : Text("Edit Gateway Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingRule == nil ? LocalizedStringKey("Create") : LocalizedStringKey("Save")) {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            do {
                                if let editingRule {
                                    try await viewModel.updateRule(
                                        editingRule,
                                        name: name.trimmingCharacters(in: .whitespaces),
                                        description: ruleDescription.trimmingCharacters(in: .whitespaces),
                                        enabled: isEnabled,
                                        action: action,
                                        traffic: traffic.trimmingCharacters(in: .whitespaces)
                                    )
                                    HapticManager.notification(.success)
                                    ToastManager.shared.showSuccess("Gateway Rule Updated")
                                    dismiss()
                                    isSaving = false
                                    return
                                }
                                try await viewModel.createRule(
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    action: action,
                                    traffic: traffic.trimmingCharacters(in: .whitespaces)
                                )
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Gateway Rule Created")
                                dismiss()
                            } catch {
                                errorMessage = APIError.formatCloudflareError(error.localizedDescription)
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || traffic.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
