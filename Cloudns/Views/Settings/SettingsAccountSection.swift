import SwiftUI

// MARK: - Account group

/// The Account group of Settings: the active account with a "Switch Account" menu on the right,
/// then "Manage Accounts" (add or remove) with the number of saved accounts.
struct SettingsAccountSection: View {
    @ObservedObject private var accountManager = AccountManager.shared
    @State private var showingAccountSheet = false
    @State private var accountId = CloudflareAccountSelection.storedAccountId() ?? ""

    private var otherEmails: [String] {
        accountManager.accountEmails.filter { $0 != accountManager.activeEmail }
    }

    var body: some View {
        UnifiedCardSection(title: "Account") {
            UnifiedCardGroup {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    AccountAvatarView(identifier: accountManager.activeEmail, size: DesignTokens.Touch.minimum)
                    // The group header names this the account; no caption repeats it.
                    // Headline like the dashboard summary's identity row.
                    Group {
                        if accountManager.activeEmail.isEmpty {
                            Text("No Account Selected")
                        } else {
                            Text(verbatim: accountManager.activeEmail)
                        }
                    }
                    .font(DesignTokens.Typography.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                    Spacer(minLength: DesignTokens.Spacing.md)
                    if !otherEmails.isEmpty {
                        switchMenu
                    }
                }
                .unifiedCardRow()

                if !accountId.isEmpty {
                    UnifiedCardDivider()

                    Button {
                        HapticManager.selection()
                        copyToClipboard(accountId, toast: "Account ID Copied")
                    } label: {
                        UnifiedEntryRow(
                            "Copy Account ID", systemImage: AppSymbol.copy,
                            accessory: .none,
                            identifier: "settings-copy-account-id"
                        ) {
                            Text(verbatim: accountId)
                                .font(DesignTokens.Typography.footnote.monospaced())
                                .displayValue()
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                }

                UnifiedCardDivider()

                Button {
                    HapticManager.selection()
                    showingAccountSheet = true
                } label: {
                    UnifiedEntryRow(
                        "Manage Accounts", systemImage: AppSymbol.manageAccounts,
                        identifier: "settings-\(AppSymbol.manageAccounts)"
                    ) {
                        Text(verbatim: "\(accountManager.accountEmails.count)")
                            .displayValue()
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { accountId = CloudflareAccountSelection.storedAccountId() ?? "" }
        .onReceive(NotificationCenter.default.publisher(for: .cloudflareAccountChanged)) { _ in
            accountId = CloudflareAccountSelection.storedAccountId() ?? ""
        }
        // Switching the saved login changes whose account ID this is, too.
        .onReceive(NotificationCenter.default.publisher(for: .accountSwitched)) { _ in
            accountId = CloudflareAccountSelection.storedAccountId() ?? ""
        }
        .sheet(isPresented: $showingAccountSheet) {
            AccountsView()
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
    }

    /// Lists the other saved accounts; picking one switches at once.
    private var switchMenu: some View {
        Menu {
            ForEach(otherEmails, id: \.self) { email in
                Button {
                    accountManager.switchAccount(to: email)
                    if accountManager.activeEmail != email {
                        ToastManager.shared.showError("Couldn't Switch Account")
                    }
                } label: {
                    Text(verbatim: email)
                }
            }
        } label: {
            // The up/down chevrons mark the pill as a menu, not a status badge.
            CapsuleBadge("Switch Account", tone: .accent, systemImage: AppSymbol.expandCollapse)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("settings-switch-account")
    }
}
