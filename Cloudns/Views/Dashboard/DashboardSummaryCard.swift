import SwiftUI

// MARK: - DashboardSummaryCard

/// Top card: who is signed in (same avatar + name + "Switch Account" capsule as the Settings
/// account group), and three headline numbers (domains, items that need attention, tunnels) laid
/// out like the `StatTile`s below — icon and label on top, value underneath — each opening its
/// list. Numbers show "—" until they loaded, never a made-up zero. The account ID is not printed
/// on the card (it belongs in Settings); long-pressing the account name still copies it.
struct DashboardSummaryCard: View {
    @ObservedObject var viewModel: DashboardViewModel
    let email: String
    let onSwitchAccount: () -> Void
    let onShowAttention: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: LayoutSpacing.iconText) {
                AccountAvatarView(identifier: email.isEmpty ? displayName : email, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if viewModel.showsAccountSwitcher {
                        cloudflareAccountMenu
                    } else {
                        accountName
                    }
                    if showsEmail {
                        Text(verbatim: email)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                // Same switch entry as Settings: an accent capsule, not a bare text button.
                Button(action: onSwitchAccount) {
                    CapsuleBadge("Switch Account", tone: .accent)
                        .frame(minHeight: LayoutSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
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

            Divider()

            HStack(alignment: .center, spacing: 0) {
                NavigationLink {
                    ZonesListView(embeddedInNavigation: true)
                } label: {
                    SummaryStat(
                        title: Text("Domains"),
                        value: viewModel.summaryDomainCount,
                        systemImage: AppIcon.domains.symbol,
                        showsChevron: true,
                        isFirst: true
                    )
                }
                .buttonStyle(.plain)
                statDivider
                Button(action: onShowAttention) {
                    SummaryStat(
                        title: Text("Needs Attention"),
                        value: viewModel.summaryAttentionCount,
                        systemImage: AppSymbol.warning,
                        tone: viewModel.attentionItems.isEmpty ? nil : .warning,
                        showsChevron: !viewModel.attentionItems.isEmpty
                    )
                }
                .buttonStyle(.plain)
                statDivider
                tunnelsStat
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
    }

    private var statDivider: some View {
        Divider()
            .frame(height: 40)
    }

    @ViewBuilder
    private var tunnelsStat: some View {
        let stat = SummaryStat(
            title: Text("Tunnel"),
            value: viewModel.summaryTunnelCount,
            systemImage: AppIcon.tunnels.symbol,
            showsChevron: viewModel.accountId != nil,
            isLast: true
        )
        if let accountId = viewModel.accountId {
            NavigationLink {
                TunnelsListView(accountId: accountId)
            } label: {
                stat
            }
            .buttonStyle(.plain)
        } else {
            stat
        }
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
            .font(.headline)
            .foregroundStyle(.primary)
            .lineLimit(1)
    }

    /// Shown only when the login can reach more than one Cloudflare account.
    private var cloudflareAccountMenu: some View {
        Menu {
            Picker("Cloudflare Account", selection: Binding(
                get: { viewModel.selectedAccount?.id ?? "" },
                set: { newId in
                    guard let account = viewModel.accounts.first(where: { $0.id == newId }) else { return }
                    HapticManager.selection()
                    viewModel.selectAccount(account)
                }
            )) {
                ForEach(viewModel.accounts) { account in
                    Text(verbatim: account.name).tag(account.id)
                }
            }
        } label: {
            HStack(spacing: 4) {
                accountName
                Image(systemName: AppSymbol.expandCollapse)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: LayoutSpacing.minTapTarget)
            .contentShape(Rectangle())
        }
        .selectableMenuValue()
        .accessibilityLabel("Switch Cloudflare Account")
        .accessibilityValue(Text(verbatim: displayName))
    }
}

// MARK: - SummaryStat

/// One headline number in the `StatTile` shape: theme-colored icon and label on top (chevron at
/// the trailing edge when the stat opens something), value underneath. `tone` colors the icon
/// and value only for a real status (items that need attention), never for a plain count; with
/// no tone the icon is the usual outlined theme glyph, with no tile behind it.
private struct SummaryStat: View {
    let title: Text
    let value: String?
    let systemImage: String
    var tone: StatusTone?
    var showsChevron = false
    /// The outer stats align with the card padding; the inner edges clear their divider.
    var isFirst = false
    var isLast = false

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
            HStack(spacing: 6) {
                icon
                    .frame(height: IconSpec.inline.columnWidth)
                title
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if showsChevron {
                    RowChevron()
                }
            }
            Text(verbatim: StatTile.displayValue(value))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(tone?.textColor ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.leading, isFirst ? 0 : 10)
        .padding(.trailing, isLast ? 0 : 10)
        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if let tone {
            Image(systemName: systemImage)
                .font(.system(size: IconSpec.inline.pointSize, weight: .semibold))
                .foregroundStyle(tone.textColor)
                .frame(width: IconSpec.inline.columnWidth)
                .accessibilityHidden(true)
        } else {
            ListRowIcon(icon: systemImage, style: .inline)
        }
    }
}
