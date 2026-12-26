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
        Section {
            HStack(spacing: LayoutSpacing.iconText) {
                AccountAvatarView(identifier: accountManager.activeEmail, size: 44)
                // Title over a caption, like every other two-line row: the caption says why
                // this account leads the group, so the bigger avatar reads as a header row
                // rather than a misaligned entry row.
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        if accountManager.activeEmail.isEmpty {
                            Text("No Account Selected")
                        } else {
                            Text(verbatim: accountManager.activeEmail)
                        }
                    }
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    if !accountManager.activeEmail.isEmpty {
                        Text("Active Account")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if !otherEmails.isEmpty {
                    switchMenu
                }
            }
            .padding(.vertical, 4)

            if !accountId.isEmpty {
                FeatureButtonRow(
                    title: "Copy Account ID", icon: AppSymbol.copy,
                    identifier: "settings-copy-account-id",
                    trailing: {
                        Text(verbatim: accountId)
                            .displayValue()
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                ) {
                    copyToClipboard(accountId, toast: "Account ID Copied")
                }
            }

            FeatureButtonRow(
                title: "Manage Accounts", icon: AppSymbol.members,
                identifier: "settings-\(AppSymbol.members)",
                trailing: {
                    HStack(spacing: 6) {
                        Text(verbatim: "\(accountManager.accountEmails.count)")
                            .displayValue()
                        RowChevron()
                    }
                }
            ) {
                showingAccountSheet = true
            }
        } header: {
            Text("Account")
        }
        .onAppear { accountId = CloudflareAccountSelection.storedAccountId() ?? "" }
        .onReceive(NotificationCenter.default.publisher(for: .cloudflareAccountChanged)) { _ in
            accountId = CloudflareAccountSelection.storedAccountId() ?? ""
        }
        .sheet(isPresented: $showingAccountSheet) {
            AccountsView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    /// Lists the other saved accounts; picking one switches at once.
    private var switchMenu: some View {
        Menu {
            ForEach(otherEmails, id: \.self) { email in
                Button {
                    accountManager.switchAccount(to: email)
                } label: {
                    Text(verbatim: email)
                }
            }
        } label: {
            // The up/down chevrons mark the pill as a menu, not a status badge.
            CapsuleBadge("Switch Account", tone: .accent, systemImage: AppSymbol.expandCollapse)
        }
        .accessibilityIdentifier("settings-switch-account")
    }
}
