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
            UnifiedCardPage {
                if !accountManager.activeEmail.isEmpty {
                    UnifiedCardSection(title: "Active Account") {
                        UnifiedCardGroup {
                            activeAccountHeroRow(email: accountManager.activeEmail)
                                .unifiedCardRow()
                        }
                    }
                }

                let otherEmails = accountManager.accountEmails.filter { $0 != accountManager.activeEmail }
                if !otherEmails.isEmpty {
                    UnifiedCardSection(title: Text("Other Saved Accounts (\(otherEmails.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(otherEmails.enumerated()), id: \.element) { index, email in
                                if index > 0 {
                                    UnifiedCardDivider()
                                }
                                Button {
                                    switchAccount(to: email)
                                } label: {
                                    accountRow(email: email)
                                        .unifiedCardRow()
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        emailToRemove = email
                                        showingRemoveAccountAlert = true
                                    } label: {
                                        Label("Remove", systemImage: AppSymbol.delete)
                                    }
                                }
                                .accessibilityAction(named: Text("Remove")) {
                                    emailToRemove = email
                                    showingRemoveAccountAlert = true
                                }
                            }
                        }
                    }
                }

                UnifiedCardSection(content: {
                    UnifiedCardGroup {
                        Button {
                            HapticManager.impact(.light)
                            isShowingAddAccount = true
                        } label: {
                            // One line like every other row in the sheet; a subtitle
                            // made this the only double-height row.
                            UnifiedEntryRow(
                                "Add Another Account", systemImage: AppSymbol.addMember
                            )
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                    }
                }, footer: {
                    // Keychain note as the section footer, like every other explanation in
                    // the app, instead of a card of its own.
                    SectionFootnote(
                        text: "API keys stay in the iOS Keychain on this device."
                    )
                })
            }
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
                    withAnimation(DesignTokens.Motion.standard) {
                        // The credential may survive deletion; only then is the
                        // account still listed and no success may be reported.
                        if accountManager.removeAccount(email: email) {
                            ToastManager.shared.showSuccess("Account Removed")
                        } else {
                            ToastManager.shared.showError("Couldn't Remove Account")
                        }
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
        // Same avatar size as the other account rows, so every e-mail in the sheet starts on
        // one line; the section header and the badges mark this row as the active one. The
        // copy button sits on the trailing edge instead of stretching the title line to a
        // 44 pt tall band, and there is no checkmark repeating the "Active" badge.
        HStack(spacing: DesignTokens.Spacing.iconText) {
            AccountAvatarView(identifier: email)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                Text(verbatim: email)
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                // The section header already says this is the active account;
                // the badge only names the credential type.
                Text("Global Key")
                    .capsuleBadge(.accent)
            }

            Spacer(minLength: DesignTokens.Spacing.sm)

            Button {
                copyToClipboard(email, toast: "Account Email Copied")
            } label: {
                Image(systemName: AppSymbol.copy)
                    .symbolRenderingMode(.monochrome)
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Copy"))
            .buttonStyle(.plain)
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
    }

    // MARK: - Account Row

    @ViewBuilder
    private func accountRow(email: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            AccountAvatarView(identifier: email)

            // No credential caption per row: every saved account uses a
            // Global API Key, named once on the active row above.
            Text(verbatim: email)
                .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Text("Switch")
                .capsuleBadge(.accent)
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
        .frame(minHeight: DesignTokens.Touch.minimum)
        .contentShape(Rectangle())
    }

    private func switchAccount(to email: String) {
        HapticManager.selection()
        withAnimation(DesignTokens.Motion.spring) {
            accountManager.switchAccount(to: email)
            // Switching is a no-op when the saved credential is missing.
            if accountManager.activeEmail == email {
                ToastManager.shared.showSuccess("Switched to \(email)")
            } else {
                ToastManager.shared.showError("Couldn't Switch Account")
            }
        }
    }
}
