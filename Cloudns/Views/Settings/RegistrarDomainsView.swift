import SwiftUI

// MARK: - RegistrarDomainsView

struct RegistrarDomainsView: View {
    @StateObject private var viewModel: RegistrarDomainsViewModel
    @State private var searchText = ""

    /// Icon column at the current Dynamic Type size (capped like `UnifiedCardDivider`),
    /// so the expiry indent keeps meeting the domain text at large sizes.
    @ScaledMetric(relativeTo: .body) private var scaledColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var indent: CGFloat {
        min(max(scaledColumn, DesignTokens.Icon.Spec.listRow.columnWidth), DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
            + DesignTokens.Spacing.iconText
    }

    private var filteredDomains: [RegistrarDomain] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return viewModel.domains }
        return viewModel.domains.filter { $0.name.localizedStandardContains(query) }
    }

    init(accountId: String) {
        _viewModel = StateObject(wrappedValue: RegistrarDomainsViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            if !filteredDomains.isEmpty {
                UnifiedCardSection(
                    title: Text("Registered Domains (\(filteredDomains.count))"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardRows(items: filteredDomains) { domain in
                            NavigationLink {
                                RegistrarDomainDetailView(domainName: domain.name, viewModel: viewModel)
                            } label: {
                                row(domain)
                                    .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                        }
                    },
                    footer: {
                        FeatureFooter(
                            text: "Only domains registered or transferred to Cloudflare Registrar are listed. Nameservers are managed on the zone."
                        )
                    }
                )
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search Domains"
        )
        // A failed refresh keeps the loaded domains on screen (see AccountMembersView).
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Registrar Domains…",
            error: viewModel.domains.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.domains.isEmpty,
            empty: EmptyStateConfig(
                title: "No Registrar Domains",
                systemImage: AppSymbol.backToDomain,
                description: "This account has no domains registered with Cloudflare Registrar."
            ),
            searchQuery: filteredDomains.isEmpty && !viewModel.domains.isEmpty ? searchText : nil,
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle("Registrar")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    private func row(_ domain: RegistrarDomain) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
            SettingsTrailingRow(
                title: Text(verbatim: domain.name),
                systemImage: AppSymbol.domain,
                showsChevron: true
            )
            // Below the row so a near expiry keeps its warning color (the row subtitle is
            // gray); the badges sit here too, so they never squeeze the domain name.
            // Stacked when one line no longer fits, instead of truncating a badge.
            ViewThatFits(in: .horizontal) {
                expiryLine(domain)
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    RegistrarExpiryText(domain: domain)
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        expiryBadges(domain)
                    }
                }
            }
            .padding(.leading, indent)
        }
    }

    private func expiryLine(_ domain: RegistrarDomain) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            RegistrarExpiryText(domain: domain)
            expiryBadges(domain)
        }
    }

    @ViewBuilder
    private func expiryBadges(_ domain: RegistrarDomain) -> some View {
        if domain.lockedKnown, domain.locked {
            CapsuleBadge("Locked", tone: .neutral, systemImage: AppSymbol.lock)
        }
        if domain.autoRenewKnown, domain.autoRenew {
            CapsuleBadge("Auto-Renew", tone: .success, systemImage: AppSymbol.sync)
        }
    }
}

// MARK: - RegistrarExpiryText

struct RegistrarExpiryText: View {
    let domain: RegistrarDomain
    /// Caption under a list row; body size when it is the value of a detail row, so it
    /// matches the values above and below it in that section.
    var font: Font = DesignTokens.Typography.caption

    var body: some View {
        if let days = domain.daysUntilExpiry() {
            Group {
                if days < 0 {
                    Text("Expired")
                } else {
                    Text("Expires in \(days) days")
                }
            }
            .font(font)
            .foregroundStyle(expiryColor(days: days))
        } else {
            Text("Expiry date unknown")
                .font(font)
                .foregroundStyle(.secondary)
        }
    }

    /// Expired is an error, expiring within a month a warning; both are fixed status colors.
    private func expiryColor(days: Int) -> Color {
        if days < 0 { return StatusTone.error.textColor }
        if days < 30 { return StatusTone.warning.textColor }
        return .secondary
    }
}

// MARK: - RegistrarDomainDetailView

struct RegistrarDomainDetailView: View {
    let domainName: String
    @ObservedObject var viewModel: RegistrarDomainsViewModel

    @State private var pending: PendingChange?

    struct PendingChange: Identifiable {
        let setting: RegistrarDomainSetting
        let value: Bool
        var id: String { setting.rawValue }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            if let domain = viewModel.domain(named: domainName) {
                // The header is its own card on the unified page, no group around it.
                ResourceHeaderCard(
                    systemImage: AppSymbol.domain,
                    title: domain.name,
                    badges: headerBadges(domain),
                    copyValuesTitle: domain.nameservers.isEmpty ? nil : "Nameservers",
                    copyValues: domain.nameservers.map {
                        HeaderCopyValue(value: $0, copiedToast: "Nameserver Copied")
                    }
                )
                infoSection(domain)
                settingsSection(domain)
            } else {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        IconListRow(
                            "Not Found",
                            subtitle: "This domain may have been removed.",
                            systemImage: AppSymbol.domain,
                            isActive: false
                        )
                        .unifiedCardRow()
                    }
                } footer: {
                    EmptyView()
                }
            }
        }
        .navigationTitle("Registrar Domain")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Change Registrar Setting",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { change in
            Button(
                change.value ? LocalizedStringKey("Turn On") : LocalizedStringKey("Turn Off"),
                role: change.value ? ButtonRole?.none : ButtonRole.destructive
            ) {
                Task { await apply(change) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            Text(message(for: change))
        }
    }

    private func headerBadges(_ domain: RegistrarDomain) -> [HeaderBadge] {
        var badges: [HeaderBadge] = []
        if let status = domain.status {
            badges.append(
                HeaderBadge(
                    verbatim: RegistrarStatusLabel.text(for: status),
                    style: .status(RegistrarStatusLabel.tone(for: status))
                )
            )
        }
        if domain.lockedKnown, domain.locked {
            badges.append(HeaderBadge("Locked", style: .neutral))
        }
        if domain.autoRenewKnown, domain.autoRenew {
            badges.append(HeaderBadge("Auto-Renew", style: .status(.success)))
        }
        return badges
    }

    private func infoSection(_ domain: RegistrarDomain) -> some View {
        UnifiedCardSection(title: "Overview") {
            UnifiedCardGroup {
                // One expiry row: relative text with the date as its value, not two rows
                // saying the same thing in different units.
                LabeledContent {
                    VStack(alignment: .trailing, spacing: DesignTokens.Spacing.xxs) {
                        RegistrarExpiryText(domain: domain, font: DesignTokens.Typography.body)
                        if let expires = domain.expiresAt {
                            Text(verbatim: String(expires.prefix(10)))
                                .font(DesignTokens.Typography.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                } label: {
                    Text("Expiry")
                }
                .unifiedCardRow()
                if let registrar = domain.currentRegistrar {
                    UnifiedCardDivider()
                    LabeledValueRow(title: "Registrar", value: registrar)
                }
                // Nameservers live once, as copyable capsules in the header card;
                // repeating them here as a text row said the same thing twice.
            }
        }
    }

    private func settingsSection(_ domain: RegistrarDomain) -> some View {
        UnifiedCardSection(
            title: Text("Settings"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    toggle(
                        "Auto-Renew", icon: AppSymbol.sync, setting: .autoRenew,
                        value: domain.autoRenew, isKnown: domain.autoRenewKnown
                    )
                    UnifiedCardDivider()
                    toggle(
                        "Registrar Lock", icon: AppSymbol.lock, setting: .locked,
                        value: domain.locked, isKnown: domain.lockedKnown
                    )
                    UnifiedCardDivider()
                    toggle(
                        "WHOIS Privacy", icon: AppSymbol.scrapeShield, setting: .privacy,
                        value: domain.privacy, isKnown: domain.privacyKnown
                    )
                }
            },
            footer: {
                FeatureFooter(
                    text: LocalizedStringKey(
                        stringLiteral: "Auto-renew charges the account's default payment method before expiry. "
                            + "Turning the lock off allows the domain to be transferred away."
                    )
                )
            }
        )
        .disabled(viewModel.updatingDomain != nil)
    }

    @ViewBuilder
    private func toggle(
        _ title: LocalizedStringKey,
        icon: String,
        setting: RegistrarDomainSetting,
        value: Bool,
        isKnown: Bool
    ) -> some View {
        if isKnown {
            // The switch only asks; the confirmation dialog applies the change, so the row keeps
            // showing the current value until then.
            FeatureToggleRow(title: title, icon: icon, settingId: nil, isOn: value) { newValue in
                pending = PendingChange(setting: setting, value: newValue)
            }
        } else {
            // The API did not report this flag; an "off" switch would be invented
            // state, and toggling it could change a setting blind.
            LabeledContent {
                Text("Unknown")
                    .displayValue()
            } label: {
                FeatureRowLabel(title: title, icon: icon)
            }
            .unifiedCardRow()
        }
    }

    private func message(for change: PendingChange) -> String {
        switch (change.setting, change.value) {
        case (.autoRenew, true):
            return String(localized: "Cloudflare will charge the default payment method up to 30 days before expiry.")
        case (.autoRenew, false):
            return String(localized: "The domain will not renew automatically and may expire.")
        case (.locked, true):
            return String(localized: "Transfers away from Cloudflare will be blocked.")
        case (.locked, false):
            return String(localized: "The domain can be transferred to another registrar while unlocked.")
        case (.privacy, true):
            return String(localized: "Contact details will be redacted from WHOIS.")
        case (.privacy, false):
            return String(localized: "Contact details may become visible in WHOIS.")
        }
    }

    private func apply(_ change: PendingChange) async {
        let ok = await viewModel.update(domain: domainName, setting: change.setting, value: change.value)
        if ok {
            ToastManager.shared.showSuccess("Registrar Setting Updated")
            HapticManager.notification(.success)
        } else if let error = viewModel.errorMessage {
            ToastManager.shared.showError(raw: error)
            HapticManager.notification(.error)
        } else {
            ToastManager.shared.showError("Failed")
            HapticManager.notification(.error)
        }
        pending = nil
    }
}

/// Readable label for the Registrar `status` value (e.g. "registrationActive").
enum RegistrarStatusLabel {
    static func text(for status: String) -> String {
        switch status.lowercased() {
        case "registrationactive", "active":
            return String(localized: "Active")
        case "registrationpending", "pending":
            return String(localized: "Registration Pending")
        case "transferpending", "pendingtransfer", "transferring":
            return String(localized: "Transfer Pending")
        case "expired", "registrationexpired":
            return String(localized: "Expired")
        case "locked":
            return String(localized: "Locked")
        default:
            return status
        }
    }

    static func tone(for status: String) -> StatusTone {
        switch status.lowercased() {
        case "registrationactive", "active", "locked":
            return .success
        case "registrationpending", "pending", "transferpending", "pendingtransfer", "transferring":
            return .warning
        case "expired", "registrationexpired":
            return .error
        default:
            return .inactive
        }
    }
}
