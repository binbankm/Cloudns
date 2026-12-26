import SwiftUI

// MARK: - CFTraceToolView

/// Cloudflare trace: which edge data center answers, client IP, WARP / Gateway state and the raw
/// `/cdn-cgi/trace` fields.
struct CFTraceToolView: View {
    @StateObject private var viewModel = CFTraceViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .cfTrace,
                detail: "Shows which Cloudflare data center answered, your public IP, and WARP or Gateway state from /cdn-cgi/trace."
            )
            inputSection
            resultsSection
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        // A trace belongs to the host it was fetched for; editing the host drops it (and the
        // export menu that would otherwise pair old fields with the new host).
        .onChange(of: viewModel.host) { _ in
            viewModel.traceFields = []
            viewModel.errorMessage = nil
        }
        .refreshable {
            if !viewModel.host.isEmpty {
                await viewModel.queryTrace()
            }
        }
        .navigationTitle("Cloudflare Trace")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !viewModel.traceFields.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            copyRawTrace()
                        } label: {
                            Label("Copy Raw Trace", systemImage: AppSymbol.copy)
                        }
                        Button {
                            copyCurlCommand()
                        } label: {
                            Label("Copy cURL Command", systemImage: AppSymbol.copy)
                        }
                    } label: {
                        Image(systemName: AppSymbol.share)
                    }
                    .accessibilityLabel("Export Trace")
                }
            }
        }
        .task {
            if viewModel.traceFields.isEmpty {
                await viewModel.queryTrace()
            }
        }
    }

    // MARK: - Input

    private var inputSection: some View {
        Section {
            ToolQueryField(
                prompt: "www.cloudflare.com or domain",
                text: $viewModel.host,
                systemImage: AppSymbol.network,
                focus: $isFieldFocused,
                onSubmit: performTrace
            )
            ToolRunButton(
                title: "Trace Edge PoP",
                runningTitle: "Tracing Edge PoP…",
                systemImage: AppSymbol.antenna,
                isRunning: viewModel.isLoading,
                isDisabled: viewModel.host.trimmingCharacters(in: .whitespaces).isEmpty,
                action: performTrace
            )
        } header: {
            Text("Target Domain / Host")
        }
    }

    // MARK: - Results

    @ViewBuilder
    private var resultsSection: some View {
        if viewModel.isLoading && viewModel.traceFields.isEmpty {
            Section {
                ToolLoadingRow(message: "Tracing Edge PoP…")
            }
        } else if !viewModel.traceFields.isEmpty {
            Section("Resolved Edge PoP") {
                popCard(colo: viewModel.coloCode, loc: viewModel.locCountry)
            }
            Section("Network & Security Context") {
                contextRows(fields: viewModel.traceFields, ip: viewModel.clientIp, warp: viewModel.warpStatus)
            }
            Section("Raw Trace Breakdown (\(viewModel.traceFields.count) Keys)") {
                rawTraceRows(fields: viewModel.traceFields)
            }
        } else if let error = viewModel.errorMessage {
            ToolErrorSection(message: error)
        } else {
            ToolEmptyHint(text: "Enter a host served by Cloudflare to see which data center answers you.")
        }
    }

    private func performTrace() {
        isFieldFocused = false
        Task { await viewModel.queryTrace() }
    }

    // MARK: - PoP

    @ViewBuilder
    private func popCard(colo: String?, loc: String?) -> some View {
        let popInfo = CloudflarePoPDatabase.shared.getPoP(code: colo)
        let city = popInfo?.city ?? colo ?? String(localized: "Edge PoP")
        let country = popInfo?.country ?? loc ?? String(localized: "Cloudflare Global Anycast")
        let subtitle: Text = {
            guard let airport = popInfo?.airport else { return Text(LocalizedStringKey(country)) }
            return Text(LocalizedStringKey(country)) + Text(verbatim: " • \(airport)")
        }()
        IconListRow(
            title: popInfo.map { Text(verbatim: "\($0.flag) ") + Text(LocalizedStringKey(city)) }
                ?? Text(LocalizedStringKey(city)),
            subtitle: subtitle,
            systemImage: AppSymbol.location
        ) {
            // Without a PoP match the title already is the colo code; don't repeat it as a badge.
            if let colo, popInfo != nil {
                Text(verbatim: colo)
                    .capsuleBadge(.accent)
            }
        }
    }

    // MARK: - Context

    @ViewBuilder
    private func contextRows(fields: [HTTPHeaderItem], ip: String?, warp: String?) -> some View {
        if let host = value(for: "h", in: fields) {
            LabeledValueRow(title: "Host", value: host, isTechnical: true)
        }
        if let ip {
            LabeledValueRow(title: "Client Public IP", value: ip, isTechnical: true)
        }
        if let warp {
            LabeledContent {
                if warp == "on" || warp == "plus" {
                    CapsuleBadge(warp == "plus" ? "WARP+ Active" : "WARP On", tone: .success)
                } else {
                    CapsuleBadge("WARP Off", tone: .neutral)
                }
            } label: {
                Text("WARP Status")
            }
        }
        if let gateway = value(for: "gateway", in: fields) {
            LabeledContent {
                if gateway == "on" {
                    CapsuleBadge("Protected", tone: .success)
                } else {
                    // Gateway off is a normal state, not a warning.
                    CapsuleBadge("Bypassed", tone: .neutral)
                }
            } label: {
                Text("Zero Trust Gateway")
            }
        }
        if let kex = value(for: "kex", in: fields) {
            LabeledValueRow(title: "Key Exchange (KEX)", value: kex, isTechnical: true)
        }
        if let tls = value(for: "tls", in: fields) {
            LabeledValueRow(title: "TLS Version", value: tls, isTechnical: true)
        }
        if let http = value(for: "http", in: fields) {
            LabeledValueRow(title: "HTTP Protocol", value: http.uppercased(), isTechnical: true)
        }
    }

    private func value(for key: String, in fields: [HTTPHeaderItem]) -> String? {
        fields.first { $0.key.lowercased() == key }?.value
    }

    // MARK: - Raw trace

    @ViewBuilder
    private func rawTraceRows(fields: [HTTPHeaderItem]) -> some View {
        ForEach(fields) { field in
            ToolKeyValueRow(
                label: Text(verbatim: field.key),
                value: field.value,
                toast: "Key-Value Copied"
            )
        }
    }

    private func copyRawTrace() {
        let text = viewModel.traceFields.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        copyToClipboard(text, toast: "Raw Trace Copied")
    }

    private func copyCurlCommand() {
        let cmd = "curl -sL https://\(viewModel.normalizedHost)/cdn-cgi/trace"
        copyToClipboard(cmd, toast: "cURL Command Copied")
    }
}
