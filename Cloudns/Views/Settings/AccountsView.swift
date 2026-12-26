import SwiftUI

// MARK: - AccountsView

struct AccountsView: View {
    @ObservedObject private var accountManager = AccountManager.shared
    @State private var isShowingAddAccount = false
    @State private var emailToRemove: String?
    @State private var showingRemoveAccountAlert = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !accountManager.activeEmail.isEmpty {
                    Section {
                        activeAccountHeroRow(email: accountManager.activeEmail)
                    } header: {
                        Text("Active Account")
                    }
                }

                let otherEmails = accountManager.accountEmails.filter { $0 != accountManager.activeEmail }
                if !otherEmails.isEmpty {
                    Section {
                        ForEach(otherEmails, id: \.self) { email in
                            Button {
                                switchAccount(to: email)
                            } label: {
                                accountRow(email: email)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                ConfirmDeleteSwipeButton("Remove", systemImage: AppSymbol.delete) {
                                    emailToRemove = email
                                    showingRemoveAccountAlert = true
                                }
                            }
                        }
                    } header: {
                        Text("Other Saved Accounts (\(otherEmails.count))")
                    } footer: {
                        Text("Tap any account to instantly switch your active Cloudflare dashboard context.")
                    }
                }

                Section {
                    Button {
                        HapticManager.impact(.light)
                        isShowingAddAccount = true
                    } label: {
                        HStack {
                            IconListRow(
                                "Add Another Account",
                                subtitle: "Manage multiple Cloudflare organizations",
                                systemImage: AppSymbol.addMember
                            )
                            RowChevron()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // Keychain note, in the shared footnote style.
                Section {
                    SectionFootnote(
                        text: "All API keys are stored in the iOS Keychain and are only available on this device after it has been unlocked."
                    )
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Accounts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // No explicit color: the global theme tint styles the toolbar button.
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $isShowingAddAccount) {
                LoginView(onLoginSuccess: {
                    isShowingAddAccount = false
                    ToastManager.shared.showSuccess("Account Added")
                })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Remove Account", isPresented: $showingRemoveAccountAlert, titleVisibility: .visible, presenting: emailToRemove) { email in
                Button("Remove '\(email)'", role: .destructive) {
                    HapticManager.notification(.warning)
                    withAnimation {
                        accountManager.removeAccount(email: email)
                        ToastManager.shared.showSuccess("Account Removed")
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { email in
                Text("Are you sure you want to remove account '\(email)'? You will need to re-authenticate to access its domains and services.")
            }
        }
    }

    // MARK: - Active Account Hero Row

    @ViewBuilder
    private func activeAccountHeroRow(email: String) -> some View {
        HStack(spacing: LayoutSpacing.iconText) {
            AccountAvatarView(identifier: email, size: 46)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(verbatim: email)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)

                    Button {
                        copyToClipboard(email, toast: "Account Email Copied")
                    } label: {
                        Image(systemName: AppSymbol.copy)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("Copy"))
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    Text("Active")
                        .capsuleBadge(.success)

                    // The app signs in with a Global API Key only (X-Auth-Email + X-Auth-Key),
                    // so the badge no longer guesses the credential type from the key's length.
                    Text("Global Key")
                        .capsuleBadge(.accent)
                }
            }

            Spacer(minLength: 6)

            SelectionCheckmark(isSelected: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Current Active Account")
        }
        .padding(.vertical, 4)
    }

    // MARK: - Account Row

    @ViewBuilder
    private func accountRow(email: String) -> some View {
        HStack(spacing: LayoutSpacing.iconText) {
            AccountAvatarView(identifier: email, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: email)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("Global API Key")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text("Switch")
                .capsuleBadge(.accent)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func switchAccount(to email: String) {
        HapticManager.selection()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            accountManager.switchAccount(to: email)
            ToastManager.shared.showSuccess("Switched to \(email)")
        }
    }
}
