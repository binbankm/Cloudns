import SwiftUI

// MARK: - WhoisToolView

/// WHOIS / RDAP lookup: registrar, lifecycle dates, registry statuses and nameservers of a domain.
struct WhoisToolView: View {
    @StateObject private var viewModel = WhoisViewModel()
    @FocusState private var isFieldFocused: Bool

    private let presets = ["cloudflare.com", "apple.com", "github.com", "google.com"]

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .whois,
                detail: "Queries RDAP registries for registrar and lifecycle dates, with a DNS delegation fallback."
            )
            inputSection
            if viewModel.isLoading && viewModel.info == nil {
                Section {
                    ToolLoadingRow(message: "Querying Whois Database…")
                }
            } else if let info = viewModel.info {
                Section("Domain Registration") {
                    registrationRows(info: info)
                }
                if info.dnsProvider != nil
                    || (info.registrar == nil && info.created == nil && info.expires == nil) {
                    // DNS-delegation fallback (or a registry record without registration
                    // details) must not read as a complete registration record.
                    ToolEmptyHint(text: "Registration details were not available from RDAP; showing DNS delegation only.")
                }
                if !info.statuses.isEmpty {
                    Section("Registry Statuses (\(info.statuses.count))") {
                        statusesRows(info: info)
                    }
                }
                if !info.nameservers.isEmpty {
                    Section("Authoritative Nameservers (\(info.nameservers.count))") {
                        nameserversRows(info: info)
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a domain, or tap an example, to look up its registrar and expiry date.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        // A record belongs to the domain it was looked up for.
        .onChange(of: viewModel.domainInput) { _ in
            viewModel.info = nil
            viewModel.errorMessage = nil
        }
        .refreshable {
            if !viewModel.domainInput.isEmpty {
                await viewModel.performLookup()
            }
        }
        .navigationTitle("WHOIS & RDAP")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var inputSection: some View {
        Section {
            ToolQueryField(
                prompt: "example.com",
                text: $viewModel.domainInput,
                systemImage: AppSymbol.Tool.whois,
                focus: $isFieldFocused,
                onSubmit: performLookup
            )
            ToolPresetChips(presets: presets, selected: viewModel.domainInput) { preset in
                viewModel.domainInput = preset
                performLookup()
            }
            ToolRunButton(
                title: "Query WHOIS Directory",
                runningTitle: "Querying RDAP…",
                systemImage: AppSymbol.domain,
                isRunning: viewModel.isLoading,
                isDisabled: viewModel.domainInput.trimmingCharacters(in: .whitespaces).isEmpty,
                action: performLookup
            )
        } header: {
            Text("Domain / Hostname")
        }
    }

    private func performLookup() {
        isFieldFocused = false
        Task { await viewModel.performLookup() }
    }

    // MARK: - Registration

    @ViewBuilder
    private func registrationRows(info: WhoisInfo) -> some View {
        LabeledValueRow(title: "Domain Name", value: info.domain, isTechnical: true)
        if let registrar = info.registrar {
            LabeledValueRow(title: "Registrar", value: registrar)
        }
        if let dnsProvider = info.dnsProvider {
            LabeledValueRow(title: "DNS Provider", value: dnsProvider)
        }
        if let created = info.created {
            LabeledValueRow(title: "Created Date", value: created.displayFormatted(date: .abbreviated, time: .shortened))
        }
        if let updated = info.updated {
            LabeledValueRow(title: "Updated Date", value: updated.displayFormatted(date: .abbreviated, time: .shortened))
        }
        if let expires = info.expires {
            LabeledContent {
                VStack(alignment: .trailing, spacing: 4) {
                    Text(verbatim: expires.displayFormatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline.monospacedDigit())
                        .displayValue()
                    expiryBadge(for: expires)
                }
            } label: {
                Text("Expiration Date")
            }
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
        ForEach(info.statuses, id: \.self) { status in
            ToolCopyValueRow(
                value: status,
                systemImage: AppSymbol.rules,
                toast: "Status Copied",
                copyMenuTitle: "Copy Status"
            )
        }
    }

    // MARK: - Nameservers

    @ViewBuilder
    private func nameserversRows(info: WhoisInfo) -> some View {
        ForEach(info.nameservers, id: \.self) { nameserver in
            ToolCopyValueRow(
                value: nameserver.lowercased(),
                systemImage: AppSymbol.dnsRecords,
                toast: "Nameserver Copied",
                copyMenuTitle: "Copy Nameserver"
            )
        }
    }
}
