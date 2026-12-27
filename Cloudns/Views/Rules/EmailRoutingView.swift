import SwiftUI

// MARK: - EmailRoutingView

// Apple HIG Compliant Cloudflare Email Routing & Address Forwarding Hub

struct EmailRoutingView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel: EmailRoutingViewModel
    @State private var showingAddRuleSheet = false
    @State private var showingAddDestinationSheet = false
    @State private var ruleToDelete: EmailRoutingRule?
    @State private var showingDeleteAlert = false
    @State private var destinationToDelete: EmailDestinationAddress?
    @State private var showingDeleteDestinationAlert = false
    @State private var ruleToEdit: EmailRoutingRule?

    init(zoneId: String, zoneName: String = "") {
        self.zoneId = zoneId
        self.zoneName = zoneName
        _viewModel = StateObject(wrappedValue: EmailRoutingViewModel(zoneId: zoneId))
    }

    private var statusDescription: String {
        if let status = viewModel.settings?.status {
            return APIValueLabel.string(status)
        }
        return String(localized: viewModel.hasFetchedData ? "Unknown" : "Configuring")
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchData() }) {
            // Destinations first: rules cannot be created until one is
            // verified, so the prerequisite sits above what needs it.
            statusSection
            destinationsSection
            rulesSection
            catchAllSection
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Email Routing…",
            error: (viewModel.rules.isEmpty && viewModel.destinations.isEmpty) ? viewModel.errorMessage : nil,
            onRetry: {
                Task { await viewModel.fetchData() }
            }
        )
        .navigationTitle("Email Routing")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAddRuleSheet) {
            AddEmailRuleView(viewModel: viewModel, zoneName: zoneName)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $ruleToEdit) { rule in
            AddEmailRuleView(viewModel: viewModel, zoneName: zoneName, editingRule: rule)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingAddDestinationSheet) {
            AddDestinationAddressSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Email Rule", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
            let ruleName = emailRuleName(rule)
            Button("Delete '\(ruleName)'", role: .destructive) {
                Task {
                    if await viewModel.deleteRule(ruleId: rule.id) {
                        ToastManager.shared.showSuccess("Email Rule Deleted")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { rule in
            let ruleName = emailRuleName(rule)
            Text("Are you sure you want to delete email rule '\(ruleName)'?")
        }
        .confirmationDialog(
            "Delete Destination",
            isPresented: $showingDeleteDestinationAlert, titleVisibility: .visible, presenting: destinationToDelete) { dest in
                Button("Delete '\(dest.email)'", role: .destructive) {
                    Task {
                        if await viewModel.deleteDestination(addressId: dest.id) {
                            ToastManager.shared.showSuccess("Destination Deleted")
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
        } message: { dest in
            Text("Rules that forward to '\(dest.email)' will stop delivering mail. Are you sure you want to delete this destination?")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }

    private func emailRuleName(_ rule: EmailRoutingRule) -> String {
        let name = rule.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, !name.isEmpty { return name }
        let match = rule.matchAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match, !match.isEmpty { return match }
        return String(localized: "Rule")
    }

    @ViewBuilder
    private func ruleRow(_ rule: EmailRoutingRule) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
            IconListRow(
                title: ruleTitle(rule),
                subtitle: Text(verbatim: rule.actionSummary),
                systemImage: AppSymbol.routing,
                isActive: rule.isEnabled
            ) {
                Text(rule.isEnabled ? LocalizedStringKey("Active") : LocalizedStringKey("Disabled"))
                    .capsuleBadge(rule.isEnabled ? .success : .neutral)
            }
            if rule.isWranglerManaged {
                Label {
                    Text(
                        rule.isEditable
                            ? LocalizedStringKey("Managed by a Worker (wrangler)")
                            : LocalizedStringKey("Managed by a Worker (wrangler). Edit it in the Worker's configuration.")
                    )
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .font(DesignTokens.Typography.caption2)
                .foregroundStyle(StatusTone.warning.textColor)
                .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            }
        }
    }

    private func ruleTitle(_ rule: EmailRoutingRule) -> Text {
        if let match = rule.matchAddress {
            return Text(verbatim: match)
        }
        if rule.isCatchAll {
            return Text("Catch-all")
        }
        if let name = rule.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Text(verbatim: name)
        }
        return Text("Rule")
    }

    @ViewBuilder
    private func destinationRow(_ dest: EmailDestinationAddress) -> some View {
        IconListRow(
            title: Text(verbatim: dest.email),
            systemImage: AppSymbol.email,
            isActive: dest.isVerified
        ) {
            Text(dest.isVerified ? LocalizedStringKey("Verified") : LocalizedStringKey("Pending"))
                .capsuleBadge(dest.isVerified ? .success : .warning)
        }
    }
}

// MARK: - AddDestinationAddressSheetView (Inlined & Cohesive)

struct AddDestinationAddressSheetView: View {
    @ObservedObject var viewModel: EmailRoutingViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: email) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSubmitting = false
    @State private var submitError: String?
    @FocusState private var isFocused: Bool

    var isValidEmail: Bool {
        let pattern = #"^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,64}$"#
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let errorMessage = submitError, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Destination Email", text: $email,
                            prompt: "name@example.com", keyboard: .emailAddress, autocapitalization: .never
                        )
                        .autocorrectionDisabled()
                        .focused($isFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            if isValidEmail && !isSubmitting {
                                submit()
                            }
                        }
                    }
                } footer: {
                    FeatureFooter(
                        text: """
                        Cloudflare will send a verification email with an activation link to this address. \
                        You must verify it before forwarding emails to it.
                        """
                    )
                }
            }
            .keyboardDismissible()
            .navigationTitle("Add Destination")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Send Verification")
                                .fontWeight(DesignTokens.Weight.semibold)
                        }
                    }
                    .disabled(!isValidEmail || isSubmitting)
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
            .onAppear { isFocused = true }
        }
    }

    private func submit() {
        let target = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }

        isSubmitting = true
        Task {
            let success = await viewModel.addDestination(email: target)
            isSubmitting = false
            if success {
                HapticManager.notification(.success)
                ToastManager.shared.showSuccess("Verification Email Sent")
                dismiss()
            } else {
                HapticManager.notification(.error)
                submitError = viewModel.errorMessage
            }
        }
    }
}

// MARK: - Sections

extension EmailRoutingView {
    @ViewBuilder
    private var statusSection: some View {
        UnifiedCardSection(content: {
            UnifiedCardGroup {
                FeatureToggleRow(
                    title: "Enabled", icon: AppSymbol.email,
                    settingId: nil,
                    isOn: viewModel.settings?.isEnabled ?? false,
                    isReady: viewModel.hasFetchedData && viewModel.settings != nil,
                    subtitle: Text(verbatim: statusDescription)
                ) { enabled in
                    Task {
                        if await viewModel.succeeded({ await viewModel.toggleEnabled(enabled) }) {
                            ToastManager.shared.showSuccess(
                                enabled ? LocalizedStringKey("Email Routing Enabled") : LocalizedStringKey("Email Routing Disabled")
                            )
                        }
                    }
                }
            }
        }, footer: {
            FeatureFooter(
                text: "When enabled, Cloudflare receives incoming emails for your domain and forwards them according to your routing rules."
            )
        })
    }

    /// Current catch-all action as a picker value: "drop" or "forward:<address>".
    private var catchAllActionValue: String {
        guard let action = viewModel.catchAllRule?.actions.first, action.type == "forward",
              let destination = action.value?.first else { return "drop" }
        return "forward:\(destination)"
    }

    private var catchAllActionOptions: [FeatureOption<String>] {
        var options = [FeatureOption(value: "drop", title: "Drop")]
        options += viewModel.verifiedDestinations.map {
            FeatureOption(value: "forward:\($0.email)", title: LocalizedStringKey($0.email))
        }
        // Keep the current destination selectable even if it was unverified since.
        if catchAllActionValue != "drop", !options.contains(where: { $0.value == catchAllActionValue }) {
            options.append(FeatureOption(
                value: catchAllActionValue,
                title: LocalizedStringKey(String(catchAllActionValue.dropFirst("forward:".count)))
            ))
        }
        return options
    }

    @ViewBuilder
    private var catchAllSection: some View {
        UnifiedCardSection(title: Text("Catch-All Rule"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                FeatureToggleRow(
                    title: "Catch-all Email", icon: AppSymbol.catchAll,
                    settingId: nil,
                    isOn: viewModel.catchAllRule?.isEnabled ?? false,
                    isReady: viewModel.hasFetchedData && viewModel.catchAllRule != nil,
                    subtitle: viewModel.catchAllRule == nil
                        ? Text("Drop all unmatched emails") : nil
                ) { enabled in
                    Task {
                        if await viewModel.succeeded({ await viewModel.toggleCatchAll(enabled: enabled) }) {
                            ToastManager.shared.showSuccess(
                                enabled ? LocalizedStringKey("Catch-all Enabled") : LocalizedStringKey("Catch-all Disabled")
                            )
                        }
                    }
                }
                if viewModel.catchAllRule?.isEnabled == true {
                    UnifiedCardDivider()
                    FeaturePickerRow(
                        title: "Forward to", icon: AppSymbol.routing,
                        settingId: nil,
                        selection: catchAllActionValue,
                        options: catchAllActionOptions,
                        isReady: viewModel.hasFetchedData
                    ) { value in
                        Task {
                            let forwardTo = value.hasPrefix("forward:") ? String(value.dropFirst("forward:".count)) : nil
                            if await viewModel.succeeded({
                                await viewModel.setCatchAllAction(forwardTo == nil ? "drop" : "forward", forwardTo: forwardTo)
                            }) {
                                ToastManager.shared.showSuccess("Saved")
                            }
                        }
                    }
                }
            }
        }, footer: {
            FeatureFooter(text: "Action for emails sent to addresses on this domain that do not match any explicit routing rule.")
        })
    }

    @ViewBuilder
    private var rulesSection: some View {
        UnifiedCardSection(title: Text("Custom Rules"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                if viewModel.rules.isEmpty {
                    InlineEmptyRow("No custom routing rules configured.")
                        .unifiedCardRow()
                } else {
                    ForEach(Array(viewModel.rules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 {
                            UnifiedCardDivider()
                        }
                        Button {
                            if rule.matchAddress != nil, rule.isEditable { ruleToEdit = rule }
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                ruleRow(rule)
                                if rule.matchAddress != nil, rule.isEditable {
                                    RowChevron()
                                }
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .disabled(rule.matchAddress == nil || !rule.isEditable)
                        .contextMenu {
                            if rule.matchAddress != nil, rule.isEditable {
                                Button {
                                    ruleToEdit = rule
                                } label: {
                                    Label("Edit Rule", systemImage: AppSymbol.edit)
                                }
                            }

                            if let match = rule.matchAddress {
                                Button {
                                    copyToClipboard(match, toast: "Match Address Copied")
                                } label: {
                                    Label("Copy Address", systemImage: AppSymbol.copy)
                                }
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
                        .accessibilityActions {
                            Button("Delete Rule", role: .destructive) {
                                ruleToDelete = rule
                                showingDeleteAlert = true
                                HapticManager.impact(.medium)
                            }
                        }
                    }
                }
                UnifiedCardDivider()
                FeatureButtonRow(title: "Add Email Rule", icon: AppSymbol.add, trailing: { EmptyView() }) {
                    showingAddRuleSheet = true
                }
                .disabled(viewModel.verifiedDestinations.isEmpty || !viewModel.hasFetchedData)
            }
        }, footer: {
            FeatureFooter(
                text: viewModel.verifiedDestinations.isEmpty
                    ? "To create forwarding rules, you must first add and verify at least one destination address above."
                    : "Forward custom domain addresses to your verified email inboxes."
            )
        })
    }

    @ViewBuilder
    private var destinationsSection: some View {
        UnifiedCardSection(title: Text("Destination Addresses"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                if viewModel.destinations.isEmpty {
                    InlineEmptyRow("No destination addresses added.")
                        .unifiedCardRow()
                } else {
                    ForEach(Array(viewModel.destinations.enumerated()), id: \.element.id) { index, dest in
                        if index > 0 {
                            UnifiedCardDivider()
                        }
                        destinationRow(dest)
                            .unifiedCardRow()
                            .contextMenu {
                                Button {
                                    copyToClipboard(dest.email, toast: "Destination Email Copied")
                                } label: {
                                    Label("Copy Email", systemImage: AppSymbol.copy)
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    destinationToDelete = dest
                                    showingDeleteDestinationAlert = true
                                } label: {
                                    Label("Delete Destination", systemImage: AppSymbol.delete)
                                }
                            }
                            .accessibilityActions {
                                Button("Delete Destination", role: .destructive) {
                                    HapticManager.impact(.medium)
                                    destinationToDelete = dest
                                    showingDeleteDestinationAlert = true
                                }
                            }
                    }
                }
                UnifiedCardDivider()
                FeatureButtonRow(title: "Add Destination Address", icon: AppSymbol.add, trailing: { EmptyView() }) {
                    showingAddDestinationSheet = true
                }
                .disabled(!viewModel.hasFetchedData)
            }
        }, footer: {
            FeatureFooter(text: "Destination addresses must be verified via confirmation email before rules can forward to them.")
        })
    }
}
