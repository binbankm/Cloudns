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
        List {
            if !viewModel.members.isEmpty {
                Section {
                    ForEach(viewModel.members) { member in
                        NavigationLink {
                            AccountMemberDetailView(memberId: member.id, viewModel: viewModel)
                        } label: {
                            AccountMemberRow(member: member)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ConfirmDeleteSwipeButton("Remove", systemImage: AppSymbol.removeMember) {
                                memberToRemove = member
                            }
                        }
                    }
                } header: {
                    Text("Members (\(viewModel.members.count))")
                } footer: {
                    Text("Managing members requires the Super Administrator role on this account.")
                }
            }
        }
        .listStyle(.insetGrouped)
        // A failed refresh keeps the loaded members on screen; the full-page error is only
        // for a first load that produced nothing. The raw message also keeps plan-restriction
        // detection working, which the LocalizedStringKey overload lost.
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Members…",
            error: viewModel.members.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.members.isEmpty,
            empty: EmptyStateConfig(title: "No Members", systemImage: AppSymbol.members),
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
                }
                .accessibilityLabel("Invite Member")
            }
        }
        .sheet(isPresented: $showingInvite) {
            AccountMemberInviteSheet(viewModel: viewModel)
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
        .refreshable { await viewModel.load() }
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
        IconListRow(
            title: Text(verbatim: member.displayName),
            subtitle: subtitle,
            systemImage: AppSymbol.member,
            isActive: !member.isPending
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
            HStack(spacing: LayoutSpacing.iconText) {
                ProgressView()
                Text("Loading…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else if roles.isEmpty {
            InlineEmptyRow("No roles available.")
        }
        ForEach(roles) { role in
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
        }
    }
}

// MARK: - AccountMemberInviteSheet

struct AccountMemberInviteSheet: View {
    @ObservedObject var viewModel: AccountMembersViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var selection: Set<String> = []
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "E-mail", text: $email,
                        prompt: "name@example.com", keyboard: .emailAddress, autocapitalization: .never
                    )
                    .autocorrectionDisabled()
                } footer: {
                    Text("Cloudflare sends an invitation e-mail. The member stays pending until it is accepted.")
                }
                Section("Roles") {
                    if let rolesError = viewModel.rolesError {
                        ErrorMessageText(rolesError, font: .caption, alignment: .leading)
                    }
                    AccountRolePicker(
                        roles: viewModel.roles,
                        hasLoadedRoles: viewModel.hasLoadedRoles,
                        selection: $selection
                    )
                }
                PlanAwareErrorSection(message: errorText)
            }
            .keyboardDismissible()
            .navigationTitle("Invite Member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Invite") {
                        Task {
                            errorText = await viewModel.invite(email: email, roleIds: selection)
                            if errorText == nil {
                                ToastManager.shared.showSuccess("Invitation Sent")
                                dismiss()
                            }
                        }
                    }
                    .disabled(!AccountMemberPayload.isValidEmail(email) || selection.isEmpty || viewModel.isSaving)
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving)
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
    @State private var didLoadSelection = false
    @State private var showingSaveConfirm = false
    @State private var showingRemoveConfirm = false
    @State private var errorText: String?

    private var member: AccountMember? { viewModel.members.first { $0.id == memberId } }

    var body: some View {
        List {
            if let member {
                headerSection(member)
                overview(member)
                rolesSection(member)
                PlanAwareErrorSection(message: errorText)
                Section {
                    FeatureDestructiveRow(title: "Remove Member", icon: AppSymbol.removeMember) {
                        showingRemoveConfirm = true
                    }
                }
            } else {
                // The member was removed (here or elsewhere) while this page was open.
                Section {
                    IconListRow(
                        "Not Found",
                        subtitle: "This member may have been removed.",
                        systemImage: AppSymbol.members,
                        isActive: false
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Text(verbatim: member?.displayName ?? ""))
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
            didLoadSelection = true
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
        guard let member, !member.usesPoliciesOnly, !viewModel.isSaving, viewModel.hasLoadedRoles else { return false }
        return !selection.isEmpty && selection != member.roleIds
    }

    private func headerSection(_ member: AccountMember) -> some View {
        Section {
            ResourceHeaderCard(
                systemImage: AppSymbol.member,
                title: member.displayName,
                subtitle: member.email.isEmpty || member.email == member.displayName
                    ? nil
                    : member.email,
                badges: [
                    member.isPending
                        ? HeaderBadge("Invitation Pending", style: .status(.warning))
                        : HeaderBadge("Accepted", style: .status(.success))
                ]
            )
            .cardListRow()
        }
    }

    private func overview(_ member: AccountMember) -> some View {
        Section("Overview") {
            LabeledValueRow(title: "E-mail", value: member.email, isTechnical: true)
            if let twoFactor = member.twoFactorEnabled {
                LabeledValueRow(
                    title: "Two-Factor Authentication",
                    value: twoFactor ? String(localized: "On") : String(localized: "Off")
                )
            }
        }
    }

    @ViewBuilder
    private func rolesSection(_ member: AccountMember) -> some View {
        if member.usesPoliciesOnly {
            Section("Roles") {
                InlineEmptyRow(
                    "This member is managed with permission policies. Edit them in the Cloudflare dashboard."
                )
            }
        } else {
            Section("Roles") {
                AccountRolePicker(
                    roles: viewModel.roles,
                    hasLoadedRoles: viewModel.hasLoadedRoles,
                    selection: $selection
                )
            }
        }
    }

    private func saveRoles() async {
        guard let member else { return }
        errorText = await viewModel.updateRoles(member: member, roleIds: selection)
        if errorText == nil {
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
