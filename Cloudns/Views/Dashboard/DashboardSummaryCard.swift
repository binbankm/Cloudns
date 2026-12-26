import SwiftUI

// MARK: - DashboardSummaryCard

/// Top card: who is signed in, a way to switch, and three headline numbers (domains, items that
/// need attention, tunnels), each opening its list. Numbers show "—" until they loaded, never a
/// made-up zero. The account ID is not printed on the card (it belongs in Settings); long-pressing
/// the account name still copies it.
struct DashboardSummaryCard: View {
    @ObservedObject var viewModel: DashboardViewModel
    let email: String
    let onSwitchAccount: () -> Void
    let onShowAttention: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: LayoutSpacing.iconText) {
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
                    SummaryStat(title: Text("Domains"), value: viewModel.summaryDomainCount, isFirst: true)
                }
                .buttonStyle(.plain)
                statDivider
                Button(action: onShowAttention) {
                    SummaryStat(
                        title: Text("Needs Attention"),
                        value: viewModel.summaryAttentionCount,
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
            .frame(height: 28)
    }

    @ViewBuilder
    private var tunnelsStat: some View {
        let stat = SummaryStat(title: Text("Tunnel"), value: viewModel.summaryTunnelCount)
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

/// One headline number: value first, label beside it. `tone` colors the value only for a real
/// status (items that need attention), never for a plain count.
private struct SummaryStat: View {
    let title: Text
    let value: String?
    var tone: StatusTone?
    var showsChevron = false
    /// The first stat aligns with the card padding; the others clear their divider.
    var isFirst = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: StatTile.displayValue(value))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(tone?.textColor ?? Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            title
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if showsChevron {
                Image(systemName: AppSymbol.disclosure)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tone?.textColor ?? Color.secondary)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, isFirst ? 0 : 10)
        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
