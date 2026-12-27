import SwiftUI

// MARK: - AccountMembersView

struct AccountMembersView: View {
    @StateObject private var viewModel: AccountMembersViewModel
    @State private var showingInvite = false
    @State private var memberToRemove: AccountMember?

    init(accountId: String) {
        _viewModel = StateObject(wrappedValue: AccountMembersViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            if !viewModel.members.isEmpty {
                UnifiedCardSection(
                    title: Text("Members (\(viewModel.members.count))"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardRows(items: viewModel.members) { member in
                            NavigationLink {
                                AccountMemberDetailView(memberId: member.id, viewModel: viewModel)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    AccountMemberRow(member: member)
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    memberToRemove = member
                                } label: {
                                    Label("Remove", systemImage: AppSymbol.removeMember)
                                }
                            }
                            .accessibilityAction(named: Text("Remove")) {
                                memberToRemove = member
                            }
                        }
                    },
                    footer: {
                        FeatureFooter(
                            text: "Managing members requires the Super Administrator role on this account."
                        )
                    }
                )
            }
        }
        .keyboardDismissible()
        // A failed refresh keeps the loaded members on screen; the full-page error is only
        // for a first load that produced nothing. The raw message also keeps plan-restriction
        // detection working, which the LocalizedStringKey overload lost.
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Members…",
            error: viewModel.members.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.members.isEmpty,
            empty: EmptyStateConfig(
                title: "No Members", systemImage: AppSymbol.members,
                actionTitle: "Invite Member", action: { showingInvite = true }
            ),
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle("Members")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingInvite = true
                } label: {
                    Image(systemName: AppSymbol.addMember)
                        .symbolRenderingMode(.monochrome)
                }
                .accessibilityLabel("Invite Member")
            }
        }
        .sheet(isPresented: $showingInvite) {
            AccountMemberInviteSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Remove Member",
            isPresented: Binding(get: { memberToRemove != nil }, set: { if !$0 { memberToRemove = nil } }),
            titleVisibility: .visible,
            presenting: memberToRemove
        ) { member in
            Button("Remove \(member.email)", role: .destructive) {
                Task { await remove(member) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { member in
            Text("\(member.email) will immediately lose access to this account.")
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    private func remove(_ member: AccountMember) async {
        if let error = await viewModel.remove(member: member) {
            ToastManager.shared.showError(raw: error)
            HapticManager.notification(.error)
        } else {
            ToastManager.shared.showSuccess("Member Removed")
            HapticManager.notification(.success)
        }
        memberToRemove = nil
    }
}

// MARK: - AccountMemberRow

struct AccountMemberRow: View {
    let member: AccountMember

    /// "name@example.com • Administrator" — the e-mail stays visible next to the roles
    /// instead of being replaced by them, so two members with the same name stay apart.
    /// When the title already is the e-mail, only the roles repeat below it.
    private var subtitle: Text? {
        let roles = member.roles.map(\.name).joined(separator: ", ")
        let parts = [member.displayName == member.email ? "" : member.email, roles]
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " • "))
    }

    var body: some View {
        // Pending badge on the trailing edge; three subtitle lines so a long
        // e-mail plus several roles is not cut mid-list.
        SettingsTrailingRow(
            title: Text(verbatim: member.displayName),
            subtitle: subtitle,
            systemImage: AppSymbol.member,
            isActive: member.isAccepted,
            subtitleLineLimit: 3
        ) {
            if member.isPending {
                Text("Invitation Pending")
                    .capsuleBadge(.warning)
            }
        }
    }
}

// MARK: - AccountRolePicker

struct AccountRolePicker: View {
    let roles: [AccountRole]
    /// `false` until the first roles request finishes, so "No roles available" is not
    /// flashed while the list is still loading.
    var hasLoadedRoles = true
    @Binding var selection: Set<String>

    var body: some View {
        if roles.isEmpty, !hasLoadedRoles {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                ProgressView()
                Text("Loading…")
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.secondary)
            }
            .unifiedCardRow()
        } else if roles.isEmpty {
            InlineEmptyRow("No roles available.")
                .unifiedCardRow()
        }
        ForEach(Array(roles.enumerated()), id: \.element.id) { index, role in
            if index > 0 {
                UnifiedCardDivider()
            }
            SelectionOptionRow(
                title: Text(verbatim: role.name),
                subtitle: role.description.isEmpty ? nil : Text(verbatim: role.description),
                isSelected: selection.contains(role.id)
            ) {
                if selection.contains(role.id) {
                    selection.remove(role.id)
                } else {
                    selection.insert(role.id)
                }
            }
            .unifiedCardRow()
        }
    }
}

// MARK: - AccountMemberInviteSheet

struct AccountMemberInviteSheet: View {
    @ObservedObject var viewModel: AccountMembersViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: email), String(describing: selection)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var selection: Set<String> = []
    @State private var errorText: String?

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isExistingMember: Bool {
        viewModel.members.contains { $0.email.caseInsensitiveCompare(trimmedEmail) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(content: {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "E-mail", text: $email,
                            prompt: "name@example.com", keyboard: .emailAddress, autocapitalization: .never
                        )
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                        .submitLabel(.done)
                    }
                }, footer: {
                    if isExistingMember {
                        FeatureFooter(text: "This person is already a member of this account.")
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(
                            text: "Cloudflare sends an invitation e-mail. The member stays pending until it is accepted."
                        )
                    }
                })
                UnifiedCardSection(title: "Roles") {
                    UnifiedCardGroup {
                        if let rolesError = viewModel.rolesError {
                            ErrorMessageText(rolesError, font: DesignTokens.Typography.caption, alignment: .leading)
                                .unifiedCardRow()
                            UnifiedCardDivider()
                        }
                        AccountRolePicker(
                            roles: viewModel.roles,
                            hasLoadedRoles: viewModel.hasLoadedRoles,
                            selection: $selection
                        )
                    }
                }
                UnifiedPlanAwareErrorSection(message: errorText)
            }
            .keyboardDismissible()
            .navigationTitle("Invite Member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Invite") {
                        Task {
                            errorText = await viewModel.invite(email: trimmedEmail, roleIds: selection)
                            if errorText == nil {
                                ToastManager.shared.showSuccess("Invitation Sent")
                                dismiss()
                            }
                        }
                    }
                    .disabled(!AccountMemberPayload.isValidEmail(trimmedEmail) || isExistingMember || selection.isEmpty || viewModel.isSaving)
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .task { if viewModel.roles.isEmpty { await viewModel.loadRoles() } }
        }
    }
}

// MARK: - AccountMemberDetailView

struct AccountMemberDetailView: View {
    let memberId: String
    @ObservedObject var viewModel: AccountMembersViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String> = []
    @State private var loadedRoleIds: Set<String> = []
    @State private var didLoadSelection = false
    @State private var showingSaveConfirm = false
    @State private var showingRemoveConfirm = false
    @State private var errorText: String?

    private var member: AccountMember? { viewModel.members.first { $0.id == memberId } }

    var body: some View {
        UnifiedCardPage {
            if let member {
                headerSection(member)
                overview(member)
                rolesSection(member)
                UnifiedPlanAwareErrorSection(message: errorText)
                UnifiedCardSection {
                    UnifiedCardGroup {
                        FeatureDestructiveRow(title: "Remove Member", icon: AppSymbol.removeMember) {
                            showingRemoveConfirm = true
                        }
                    }
                } footer: {
                    EmptyView()
                }
            } else {
                // The member was removed (here or elsewhere) while this page was open.
                UnifiedCardSection {
                    UnifiedCardGroup {
                        IconListRow(
                            "Not Found",
                            subtitle: "This member may have been removed.",
                            systemImage: AppSymbol.members,
                            isActive: false
                        )
                        .unifiedCardRow()
                    }
                } footer: {
                    EmptyView()
                }
            }
        }
        .navigationTitle("Member")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { showingSaveConfirm = true }
                    .disabled(!canSave)
            }
        }
        .onAppear {
            guard !didLoadSelection, let member else { return }
            selection = member.roleIds
            loadedRoleIds = member.roleIds
            didLoadSelection = true
        }
        .onChange(of: member?.roleIds) { newRoleIds in
            // Roles changed elsewhere: follow them only while the user has
            // not edited, so a stale selection cannot overwrite newer roles.
            guard let newRoleIds, selection == loadedRoleIds else { return }
            selection = newRoleIds
            loadedRoleIds = newRoleIds
        }
        .task {
            if viewModel.roles.isEmpty { await viewModel.loadRoles() }
        }
        .confirmationDialog("Save Roles", isPresented: $showingSaveConfirm, titleVisibility: .visible) {
            Button("Save") { Task { await saveRoles() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The member's roles will be replaced with the selected roles.")
        }
        .confirmationDialog("Remove Member", isPresented: $showingRemoveConfirm, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { Task { await removeMember() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This member will immediately lose access to this account.")
        }
    }

    private var canSave: Bool {
        guard let member, !member.usesPoliciesOnly, !viewModel.isSaving,
              viewModel.hasLoadedRoles, viewModel.rolesError == nil, !viewModel.roles.isEmpty else { return false }
        return !selection.isEmpty && selection != member.roleIds
    }

    private func headerSection(_ member: AccountMember) -> some View {
        // The header is its own card on the unified page, no group around it.
        ResourceHeaderCard(
            systemImage: AppSymbol.member,
            title: member.displayName,
            subtitle: member.email.isEmpty || member.email == member.displayName
                ? nil
                : member.email,
            badges: [
                member.isPending
                    ? HeaderBadge("Invitation Pending", style: .status(.warning))
                    : member.isAccepted
                    ? HeaderBadge("Accepted", style: .status(.success))
                    : HeaderBadge("Unknown", style: .neutral)
            ]
        )
    }

    @ViewBuilder
    private func overview(_ member: AccountMember) -> some View {
        // E-mail already sits in the header card; only 2FA adds information.
        if let twoFactor = member.twoFactorEnabled {
            UnifiedCardSection(title: "Overview") {
                UnifiedCardGroup {
                    LabeledValueRow(
                        title: "Two-Factor Authentication",
                        value: twoFactor ? String(localized: "On") : String(localized: "Off")
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func rolesSection(_ member: AccountMember) -> some View {
        if member.usesPoliciesOnly {
            UnifiedCardSection(title: "Roles") {
                UnifiedCardGroup {
                    InlineEmptyRow(
                        "This member is managed with permission policies. Edit them in the Cloudflare dashboard."
                    )
                    .unifiedCardRow()
                }
            }
        } else {
            UnifiedCardSection(title: "Roles") {
                UnifiedCardGroup {
                    if let rolesError = viewModel.rolesError {
                        ErrorMessageText(rolesError, font: DesignTokens.Typography.caption, alignment: .leading)
                            .unifiedCardRow()
                        UnifiedCardDivider()
                    }
                    AccountRolePicker(
                        roles: viewModel.roles,
                        hasLoadedRoles: viewModel.hasLoadedRoles,
                        selection: $selection
                    )
                }
            }
        }
    }

    private func saveRoles() async {
        guard let member else { return }
        errorText = await viewModel.updateRoles(member: member, roleIds: selection)
        if errorText == nil {
            loadedRoleIds = selection
            ToastManager.shared.showSuccess("Roles Updated")
        }
    }

    private func removeMember() async {
        guard let member else {
            errorText = BaseLoadableViewModel.staleItemMessage
            return
        }
        errorText = await viewModel.remove(member: member)
        if errorText == nil {
            ToastManager.shared.showSuccess("Member Removed")
            dismiss()
        }
    }
}

// MARK: - Unified plan-aware error

/// Card-page form of `PlanAwareErrorSection` (which is a list `Section`): the
/// same plan explanation / error row, on the unified card, and no empty card
/// while there is no error.
private struct UnifiedPlanAwareErrorSection: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            UnifiedCardSection {
                UnifiedCardGroup {
                    Group {
                        if PlanErrorTranslator.isPlanRestriction(message) {
                            PlanRestrictionContent(message: message)
                        } else {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                Image(systemName: AppSymbol.warning)
                                    .symbolRenderingMode(.monochrome)
                                    .foregroundStyle(StatusTone.error.textColor)
                                ErrorMessageText(message, font: DesignTokens.Typography.caption, alignment: .leading)
                                    .foregroundStyle(StatusTone.error.textColor)
                            }
                        }
                    }
                    .unifiedCardRow()
                }
            } footer: {
                EmptyView()
            }
        }
    }
}
