import SwiftUI

// MARK: - WhoisToolView

/// WHOIS / RDAP lookup: registrar, lifecycle dates, registry statuses and nameservers of a domain.
struct WhoisToolView: View {
    @StateObject private var viewModel = WhoisViewModel()
    @FocusState private var isFieldFocused: Bool

    private let presets = ["cloudflare.com", "apple.com", "github.com", "google.com"]

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.domainInput.isEmpty {
                await viewModel.performLookup()
            }
        }) {
            ToolHeaderSection(
                tool: .whois,
                detail: "Queries RDAP registries for registrar and lifecycle dates, with a DNS delegation fallback."
            )
            inputSection
            if viewModel.isLoading && viewModel.info == nil {
                DiagnosticToolLoadingSection(message: "Querying Whois Database…")
            } else if let info = viewModel.info {
                if hasRegistrationRows(info: info) {
                    UnifiedCardSection(title: "Domain Registration") {
                        UnifiedCardGroup {
                            registrationRows(info: info)
                        }
                    }
                }
                if info.dnsProvider != nil
                    || (info.registrar == nil && info.created == nil && info.expires == nil) {
                    // DNS-delegation fallback (or a registry record without registration
                    // details) must not read as a complete registration record.
                    ToolEmptyHint(text: "Registration details were not available from RDAP; showing DNS delegation only.")
                }
                if !info.statuses.isEmpty {
                    UnifiedCardSection(title: Text("Registry Statuses (\(info.statuses.count))")) {
                        UnifiedCardGroup {
                            statusesRows(info: info)
                        }
                    }
                }
                if !info.nameservers.isEmpty {
                    UnifiedCardSection(title: Text("Authoritative Nameservers (\(info.nameservers.count))")) {
                        UnifiedCardGroup {
                            nameserversRows(info: info)
                        }
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a domain, or tap an example, to look up its registrar and expiry date.")
            }
        }
        .keyboardDismissible()
        // A record belongs to the domain it was looked up for.
        .onChange(of: viewModel.domainInput) { _ in
            viewModel.info = nil
            viewModel.errorMessage = nil
        }
        .navigationTitle("WHOIS")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var inputSection: some View {
        UnifiedCardSection(title: "Domain / Hostname") {
            UnifiedCardGroup {
                ToolQueryField(
                    prompt: "example.com",
                    text: $viewModel.domainInput,
                    systemImage: AppSymbol.Tool.whois,
                    focus: $isFieldFocused,
                    onSubmit: performLookup
                )
                .diagnosticToolRow()
                UnifiedCardDivider()
                ToolPresetChips(presets: presets, selected: viewModel.domainInput) { preset in
                    viewModel.domainInput = preset
                    performLookup()
                }
                .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xs)
                UnifiedCardDivider()
                ToolRunButton(
                    title: "Query WHOIS Directory",
                    runningTitle: "Querying RDAP…",
                    systemImage: AppSymbol.domain,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.domainInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: performLookup
                )
            }
        }
        .disabled(viewModel.isLoading)
    }

    private func performLookup() {
        isFieldFocused = false
        Task { await viewModel.performLookup() }
    }

    // MARK: - Registration

    private func hasRegistrationRows(info: WhoisInfo) -> Bool {
        info.registrar != nil || info.dnsProvider != nil || info.created != nil
            || info.updated != nil || info.expires != nil
    }

    @ViewBuilder
    private func registrationRows(info: WhoisInfo) -> some View {
        if let registrar = info.registrar {
            LabeledValueRow(title: "Registrar", value: registrar)
        }
        if let dnsProvider = info.dnsProvider {
            if info.registrar != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "DNS Provider", value: dnsProvider)
        }
        if let created = info.created {
            if info.registrar != nil || info.dnsProvider != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Created Date", value: created.displayFormatted(date: .abbreviated, time: .shortened))
        }
        if let updated = info.updated {
            if info.registrar != nil || info.dnsProvider != nil || info.created != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Updated Date", value: updated.displayFormatted(date: .abbreviated, time: .shortened))
        }
        if let expires = info.expires {
            if info.registrar != nil || info.dnsProvider != nil || info.created != nil || info.updated != nil {
                UnifiedCardDivider()
            }
            LabeledContent {
                VStack(alignment: .trailing, spacing: DesignTokens.Spacing.xs) {
                    Text(verbatim: expires.displayFormatted(date: .abbreviated, time: .shortened))
                        .font(DesignTokens.Typography.callout.monospacedDigit())
                        .displayValue()
                    expiryBadge(for: expires)
                }
            } label: {
                Text("Expiration Date")
            }
            .unifiedCardRow()
        }
    }

    private func expiryBadge(for expires: Date) -> some View {
        let days = Int(ceil(expires.timeIntervalSinceNow / 86400))
        if days > 0 {
            return CapsuleBadge(text: Text("\(days) Days Remaining"), tone: days > 30 ? .success : .warning)
        }
        return CapsuleBadge("Expired", tone: .error)
    }

    // MARK: - Statuses

    @ViewBuilder
    private func statusesRows(info: WhoisInfo) -> some View {
        ForEach(Array(info.statuses.enumerated()), id: \.offset) { index, status in
            if index > 0 {
                UnifiedCardDivider()
            }
            ToolCopyValueRow(
                value: status,
                systemImage: AppSymbol.rules,
                toast: "Status Copied",
                copyMenuTitle: "Copy Status"
            )
            .diagnosticToolRow()
        }
    }

    // MARK: - Nameservers

    @ViewBuilder
    private func nameserversRows(info: WhoisInfo) -> some View {
        ForEach(Array(info.nameservers.enumerated()), id: \.offset) { index, nameserver in
            if index > 0 {
                UnifiedCardDivider()
            }
            ToolCopyValueRow(
                value: nameserver.lowercased(),
                systemImage: AppSymbol.dnsRecords,
                toast: "Nameserver Copied",
                copyMenuTitle: "Copy Nameserver"
            )
            .diagnosticToolRow()
        }
    }
}
