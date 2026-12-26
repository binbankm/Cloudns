import SwiftUI

// MARK: - CFIpRangesToolView

/// Cloudflare IP ranges: check whether an address is Cloudflare's, list the published IPv4/IPv6
/// blocks and export them as a server allowlist.
struct CFIpRangesToolView: View {
    @StateObject private var viewModel = CFIpRangesViewModel()
    @FocusState private var isFieldFocused: Bool
    @State private var showingExportSheet = false

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .cfIpRanges,
                detail: "Checks an IP address against Cloudflare's published IPv4 and IPv6 ranges."
            )
            Section {
                ToolQueryField(
                    prompt: "Enter IP e.g. 104.21.45.12",
                    text: $viewModel.testInput,
                    systemImage: AppSymbol.dnssec,
                    // IPv6 needs hex letters, which the numbers-and-punctuation pad lacks.
                    keyboard: .asciiCapable,
                    focus: $isFieldFocused,
                    onSubmit: testAddress
                )
                ToolRunButton(
                    title: "Test If IP Is Cloudflare Proxy",
                    systemImage: AppSymbol.verified,
                    isDisabled: viewModel.testInput.trimmingCharacters(in: .whitespaces).isEmpty
                        || (viewModel.ipv4List.isEmpty && viewModel.ipv6List.isEmpty),
                    action: testAddress
                )
            } header: {
                Text("Check an IP Address")
            }

            if let result = viewModel.matchResult {
                Section("Match Result") {
                    matchResultRow(result)
                }
            }

            if viewModel.matchResult == nil && !viewModel.isLoading && viewModel.errorMessage == nil
                && !viewModel.ipv4List.isEmpty {
                ToolEmptyHint(text: "Enter an IP address to check it against Cloudflare's published ranges.")
            }

            if viewModel.isLoading && viewModel.ipv4List.isEmpty {
                Section {
                    ToolLoadingRow(message: "Loading Cloudflare IP Ranges…")
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
                Section {
                    FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { EmptyView() }) {
                        retryFetch()
                    }
                }
                if !viewModel.ipv4List.isEmpty || !viewModel.ipv6List.isEmpty {
                    ToolEmptyHint(text: "Showing the last loaded ranges; the latest refresh failed.")
                }
            }

            if !viewModel.ipv4List.isEmpty {
                rangeSection(
                    title: Text("Official IPv4 CIDR Ranges (\(viewModel.ipv4List.count))"),
                    ranges: viewModel.ipv4List,
                    copyToast: "IPv4 Ranges Copied"
                )
            }
            if !viewModel.ipv6List.isEmpty {
                rangeSection(
                    title: Text("Official IPv6 CIDR Ranges (\(viewModel.ipv6List.count))"),
                    ranges: viewModel.ipv6List,
                    copyToast: "IPv6 Ranges Copied"
                )
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .refreshable {
            await refreshRanges()
        }
        .navigationTitle("Cloudflare IP Ranges")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingExportSheet = true
                } label: {
                    Image(systemName: AppSymbol.share)
                }
                .disabled(viewModel.ipv4List.isEmpty && viewModel.ipv6List.isEmpty)
                .accessibilityLabel("Export Rules")
            }
        }
        .sheet(isPresented: $showingExportSheet) {
            exportSheet
        }
        .task {
            if viewModel.ipv4List.isEmpty && viewModel.ipv6List.isEmpty {
                await refreshRanges()
            }
        }
    }

    private func retryFetch() {
        Task { await refreshRanges() }
    }

    /// Reloads the ranges, then re-checks the entered address so a verdict never rests on
    /// the previous list.
    private func refreshRanges() async {
        await viewModel.fetchIPRanges()
        if !viewModel.testInput.trimmingCharacters(in: .whitespaces).isEmpty {
            viewModel.testAddress()
        }
    }

    private func testAddress() {
        isFieldFocused = false
        viewModel.testAddress()
        switch viewModel.matchResult {
        case .matched:
            HapticManager.notification(.success)
        case .notCloudflare, .invalidAddress:
            HapticManager.notification(.warning)
        case nil:
            break
        }
    }

    // MARK: - Match result

    @ViewBuilder
    private func matchResultRow(_ result: CFIpRangesViewModel.MatchResult) -> some View {
        switch result {
        case .matched(let cidr):
            ToolStatusLine(tone: .success, text: Text("Official Cloudflare IP (Matched CIDR: \(cidr))"))
        case .notCloudflare:
            ToolStatusLine(tone: .error, text: Text("Not a recognized Cloudflare proxy IP"))
        case .invalidAddress:
            ToolStatusLine(tone: .warning, text: Text("Not a valid IPv4 or IPv6 address"))
        }
    }

    // MARK: - Ranges

    private func rangeSection(title: Text, ranges: [String], copyToast: LocalizedStringKey) -> some View {
        Section {
            ForEach(ranges, id: \.self) { cidr in
                ToolCopyValueRow(
                    value: cidr,
                    systemImage: AppSymbol.Tool.ipRanges,
                    toast: "CIDR Copied",
                    copyMenuTitle: "Copy CIDR"
                )
            }
        } header: {
            HStack {
                title
                Spacer()
                if !ranges.isEmpty {
                    Button {
                        copyToClipboard(ranges.joined(separator: "\n"), toast: copyToast)
                    } label: {
                        Label("Copy All", systemImage: AppSymbol.copy)
                            .font(.caption.weight(.semibold))
                    }
                }
            }
        }
    }

    // MARK: - Export

    private var exportSheet: some View {
        NavigationStack {
            List {
                Section("Format") {
                    // Six formats do not fit a segmented control; inline rows keep every
                    // name readable with the shared checkmark.
                    Picker("Format", selection: $viewModel.exportFormat) {
                        ForEach(FirewallExportFormat.allCases) { format in
                            Text(verbatim: format.title).tag(format)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("Preview") {
                    ToolMonospacedPreviewRow(text: viewModel.exportText, emptyText: "No ranges to export.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Firewall Allowlist Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { showingExportSheet = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyToClipboard(viewModel.exportText, toast: "Rules Copied")
                    } label: {
                        Image(systemName: AppSymbol.copy)
                    }
                    .disabled(viewModel.exportText.isEmpty)
                    .accessibilityLabel(Text("Copy"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
