import SwiftUI

// MARK: - DashboardSummaryCard

/// Top card: who is signed in (same avatar + name + "Switch Account" capsule as the Settings
/// account group) — identity and switching only. Counts live once, in the sections below
/// ("Needs Attention", "Overview", "Recent Domains"), so nothing is repeated here. The account
/// ID is not printed on the card (it belongs in Settings); long-pressing the account name
/// still copies it.
struct DashboardSummaryCard: View {
    @ObservedObject var viewModel: DashboardViewModel
    let email: String
    let onSwitchAccount: () -> Void

    var body: some View {
        // At accessibility text sizes the capsule moves under the name instead of
        // squeezing the account name and email into truncation.
        ViewThatFits(in: .horizontal) {
            summaryRow(stacked: false)
            summaryRow(stacked: true)
        }
        .contextMenu {
            if let accountId = viewModel.accountId {
                Button {
                    copyToClipboard(accountId, toast: "Account ID Copied")
                } label: {
                    Label {
                        Text(verbatim: accountId)
                    } icon: {
                        Image(systemName: AppSymbol.copy)
                    }
                }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    @ViewBuilder
    private func summaryRow(stacked: Bool) -> some View {
        if stacked {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.iconText) {
                identity
                switchButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .center, spacing: DesignTokens.Spacing.iconText) {
                identity
                Spacer(minLength: DesignTokens.Spacing.md)
                switchButton
            }
        }
    }

    private var identity: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.iconText) {
            AccountAvatarView(identifier: email.isEmpty ? displayName : email, size: 44)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                if viewModel.showsAccountSwitcher {
                    cloudflareAccountMenu
                } else {
                    accountName
                }
                if showsEmail {
                    Text(verbatim: email)
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Same switch entry as Settings: an accent capsule, not a bare text button.
    private var switchButton: some View {
        Button(action: onSwitchAccount) {
            CapsuleBadge("Switch Account", tone: .accent)
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var displayName: String {
        if let name = viewModel.selectedAccount?.name, !name.isEmpty { return name }
        return email.isEmpty ? String(localized: "Cloudflare Account") : email
    }

    private var showsEmail: Bool {
        !email.isEmpty && displayName != email
    }

    private var accountName: some View {
        Text(verbatim: displayName)
            .font(DesignTokens.Typography.headline)
            .foregroundStyle(.primary)
            .lineLimit(2)
            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Shown only when the login can reach more than one Cloudflare account.
    /// Same menu construction as `DropdownMenuRow` (buttons with a checkmark on the
    /// current choice, no menu `Picker`); the label stays the headline account name
    /// with the up/down chevron instead of a row title plus trailing value, because
    /// the name itself is the value here.
    private var cloudflareAccountMenu: some View {
        Menu {
            ForEach(viewModel.accounts) { account in
                Button {
                    guard account.id != viewModel.selectedAccount?.id else { return }
                    HapticManager.selection()
                    viewModel.selectAccount(account)
                } label: {
                    if account.id == viewModel.selectedAccount?.id {
                        Label { Text(verbatim: account.name) } icon: { Image(systemName: AppSymbol.select) }
                    } else {
                        Text(verbatim: account.name)
                    }
                }
            }
        } label: {
            HStack(spacing: DesignTokens.Spacing.xs) {
                accountName
                Image(systemName: AppSymbol.expandCollapse)
                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
        }
        .selectableMenuValue()
        .accessibilityLabel("Switch Cloudflare Account")
        .accessibilityValue(Text(verbatim: displayName))
    }
}
