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

    private var statusSection: some View {
        Section {
            FeatureToggleRow(
                title: "Email Routing", icon: AppSymbol.emailBadge,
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
        } header: {
            Text("Status")
        } footer: {
            FeatureFooter(
                text: "When enabled, Cloudflare receives incoming emails for your domain and forwards them according to your routing rules."
            )
        }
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

    private var catchAllSection: some View {
        Section {
            FeatureToggleRow(
                title: "Catch-all Email", icon: AppSymbol.catchAll,
                settingId: nil,
                isOn: viewModel.catchAllRule?.isEnabled ?? false,
                isReady: viewModel.hasFetchedData && viewModel.catchAllRule != nil,
                subtitle: Text(
                    verbatim: viewModel.catchAllRule?.actionSummary ?? String(localized: "Drop all unmatched emails")
                )
            ) { enabled in
                Task {
                    if await viewModel.succeeded({ await viewModel.toggleCatchAll(enabled: enabled) }) {
                        ToastManager.shared.showSuccess(
                            enabled ? LocalizedStringKey("Catch-all Enabled") : LocalizedStringKey("Catch-all Disabled")
                        )
                    }
                }
            }
            if viewModel.catchAllRule != nil {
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
        } header: {
            Text("Catch-All Rule")
        } footer: {
            FeatureFooter(text: "Action for emails sent to addresses on this domain that do not match any explicit routing rule.")
        }
    }

    private var rulesSection: some View {
        Section {
            if viewModel.rules.isEmpty {
                InlineEmptyRow("No custom routing rules configured.")
            } else {
                ForEach(viewModel.rules) { rule in
                    ruleRow(rule)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if rule.matchAddress != nil, rule.isEditable { ruleToEdit = rule }
                        }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                ruleToDelete = rule
                                showingDeleteAlert = true
                                HapticManager.impact(.medium)
                            }
                        }
                }
            }
        } header: {
            HStack {
                Text("Custom Rules")
                Spacer()
                Button {
                    showingAddRuleSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Email Rule")
                .disabled(viewModel.verifiedDestinations.isEmpty || !viewModel.hasFetchedData)
            }
        } footer: {
            FeatureFooter(
                text: viewModel.verifiedDestinations.isEmpty
                    ? "To create forwarding rules, you must first add and verify at least one destination address below."
                    : "Forward custom domain addresses to your verified email inboxes."
            )
        }
    }

    private var destinationsSection: some View {
        Section {
            if viewModel.destinations.isEmpty {
                InlineEmptyRow("No destination addresses added.")
            } else {
                ForEach(viewModel.destinations) { dest in
                    destinationRow(dest)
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                destinationToDelete = dest
                                showingDeleteDestinationAlert = true
                            }
                        }
                }
            }
        } header: {
            HStack {
                Text("Destination Addresses")
                Spacer()
                Button {
                    showingAddDestinationSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Destination Address")
                .disabled(!viewModel.hasFetchedData)
            }
        } footer: {
            FeatureFooter(text: "Destination addresses must be verified via confirmation email before rules can forward to them.")
        }
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "Create custom email addresses and forward them to personal inboxes.")
            statusSection
            catchAllSection
            rulesSection
            destinationsSection
        }
        .listStyle(.insetGrouped)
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
        }
        .sheet(item: $ruleToEdit) { rule in
            AddEmailRuleView(viewModel: viewModel, zoneName: zoneName, editingRule: rule)
        }
        .sheet(isPresented: $showingAddDestinationSheet) {
            AddDestinationAddressSheetView(viewModel: viewModel)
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
        .refreshable {
            await viewModel.fetchData()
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
        VStack(alignment: .leading, spacing: 2) {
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
                .font(.caption2)
                .foregroundStyle(StatusTone.warning.textColor)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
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
    @State private var isSubmitting = false
    @FocusState private var isFocused: Bool

    var isValidEmail: Bool {
        let pattern = #"^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,64}$"#
        return email.range(of: pattern, options: .regularExpression) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    footer: FeatureFooter(
                        text: """
                        Cloudflare will send a verification email with an activation link to this address. \
                        You must verify it before forwarding emails to it.
                        """
                    )
                ) {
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
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Destination")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Send Verification")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!isValidEmail || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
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
            }
        }
    }
}
