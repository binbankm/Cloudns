import SwiftUI

// MARK: - DNSDigToolView

/// DNS lookup over 1.1.1.1 (with optional DNSSEC check), or a latency benchmark of public resolvers.
struct DNSDigToolView: View {
    /// What the run button does.
    private enum QueryMode: Hashable {
        case singleResolver
        case benchmark
    }

    @StateObject private var viewModel = DNSDigViewModel()
    @FocusState private var isFieldFocused: Bool
    @State private var queryMode = QueryMode.singleResolver

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.domainInput.isEmpty {
                await performQuery()
            }
        }) {
            ToolHeaderSection(
                tool: .dnsDig,
                detail: "Queries the 1.1.1.1 resolver with optional DNSSEC validation, or benchmarks six public resolvers."
            )
            UnifiedCardSection(title: "Query Configuration") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "e.g. example.com",
                        text: $viewModel.domainInput,
                        systemImage: AppSymbol.domain,
                        focus: $isFieldFocused,
                        onSubmit: startQuery
                    )
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    Picker("Query Mode", selection: $queryMode) {
                        Text("1.1.1.1 Edge Query").tag(QueryMode.singleResolver)
                        Text("Multi-Resolver Benchmark").tag(QueryMode.benchmark)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: queryMode) { _ in
                        HapticManager.selection()
                        viewModel.errorMessage = nil
                    }
                    .unifiedCardRow()
                    UnifiedCardDivider()
                    // The record type drives both modes, so it stays visible (and editable) in both.
                    ToolMenuPickerRow(
                        title: "Record Type",
                        systemImage: AppSymbol.dnsRecords,
                        selection: $viewModel.selectedRecordType,
                        options: viewModel.recordTypes
                    ) { type in
                        Text(verbatim: type)
                    }
                    if queryMode == .singleResolver {
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "DNSSEC Validation",
                            icon: AppSymbol.dnssec,
                            settingId: nil,
                            isOn: viewModel.dnssecEnabled
                        ) {
                            viewModel.dnssecEnabled = $0
                            viewModel.dnsResult = nil
                        }
                    }
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: queryMode == .singleResolver ? "Query 1.1.1.1 Resolver" : "Benchmark 6 Resolvers",
                        runningTitle: "Querying Resolvers…",
                        systemImage: AppSymbol.search,
                        isRunning: viewModel.isLoading,
                        isDisabled: viewModel.domainInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: startQuery
                    )
                }
            }
            .disabled(viewModel.isLoading)

            if queryMode == .singleResolver {
                if viewModel.isLoading && viewModel.dnsResult == nil {
                    DiagnosticToolLoadingSection(message: "Resolving DNS Records…")
                } else if let result = viewModel.dnsResult {
                    UnifiedCardSection(title: Text("Resolved Answers (\(result.answers.count))")) {
                        UnifiedCardGroup {
                            LabeledContent {
                                HStack(spacing: DesignTokens.Spacing.sm) {
                                    Text(verbatim: "1.1.1.1")
                                        .font(DesignTokens.Typography.callout.monospacedDigit())
                                        .displayValue()
                                    CapsuleBadge(text: Text("\(result.latencyMs.formatted(.number.precision(.fractionLength(1)))) ms"), tone: .accent)
                                }
                            } label: {
                                Text("Resolver Engine")
                            }
                            .unifiedCardRow()

                            if result.isDNSSECValidated {
                                UnifiedCardDivider()
                                ToolStatusLine(tone: .success, text: Text("DNSSEC Validated"))
                                    .unifiedCardRow()
                            } else if viewModel.dnssecEnabled {
                                UnifiedCardDivider()
                                // Asked for validation and did not get it: say so instead of
                                // looking exactly like the toggle was off.
                                ToolStatusLine(tone: .warning, text: Text("DNSSEC Not Validated"))
                                    .unifiedCardRow()
                            }

                            if result.status != 0 {
                                UnifiedCardDivider()
                                ToolStatusLine(tone: .error, text: dnsStatusText(result.status))
                                    .unifiedCardRow()
                            }
                            if result.answers.isEmpty {
                                if result.status == 0 {
                                    UnifiedCardDivider()
                                    InlineEmptyRow("No DNS records found for this query.")
                                        .unifiedCardRow()
                                }
                            } else {
                                ForEach(result.answers) { item in
                                    UnifiedCardDivider()
                                    DNSAnswerRowView(item: item)
                                }
                            }

                            if !result.rawResponseRFC.isEmpty {
                                UnifiedCardDivider()
                                FeatureButtonRow(
                                    title: "View Raw RFC 1035 Output",
                                    icon: AppSymbol.tabTools,
                                    trailing: { EmptyView() }
                                ) {
                                    viewModel.showingRFCExport = true
                                }
                            }
                        }
                    }
                }
            } else {
                if viewModel.isLoading && viewModel.benchmarkResult == nil {
                    DiagnosticToolLoadingSection(message: "Benchmarking Public Resolvers…")
                } else if let result = viewModel.benchmarkResult, result.items.isEmpty {
                    ToolEmptyHint(text: "No DNS records found for this query.")
                } else if let result = viewModel.benchmarkResult, !result.items.isEmpty {
                    UnifiedCardSection(
                        title: Text("Resolver Latency Comparison"),
                        trailing: { EmptyView() },
                        content: {
                            UnifiedCardGroup {
                                ForEach(Array(result.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 {
                                        UnifiedCardDivider()
                                    }
                                    benchmarkRow(item, rank: index + 1)
                                }
                            }
                        },
                        footer: {
                            FeatureFooter(text: "Ranked by lowest response time. Failed resolvers are listed last.")
                        }
                    )
                }
            }

            if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading
                && (queryMode == .singleResolver ? viewModel.dnsResult == nil : viewModel.benchmarkResult == nil) {
                // Per mode: a result in the other mode must not leave this one blank.
                ToolEmptyHint(
                    text: queryMode == .singleResolver
                        ? "Enter a domain, pick a record type, then run the query."
                        : "Enter a domain, pick a record type, then benchmark the public resolvers."
                )
            }
        }
        .keyboardDismissible()
        // Results belong to the input and record type they were queried with.
        .onChange(of: viewModel.domainInput) { _ in
            viewModel.dnsResult = nil
            viewModel.benchmarkResult = nil
            viewModel.errorMessage = nil
        }
        .onChange(of: viewModel.selectedRecordType) { _ in
            HapticManager.selection()
            viewModel.dnsResult = nil
            viewModel.benchmarkResult = nil
            viewModel.errorMessage = nil
        }
        .navigationTitle("DNS Dig")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $viewModel.showingRFCExport) {
            rfcExportSheet
                .presentationDragIndicator(.visible)
        }
    }

    /// Raw answers in BIND form, in the same list template as every other sheet.
    private var rfcExportSheet: some View {
        let raw = viewModel.dnsResult?.rawResponseRFC ?? ""
        return NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Preview") {
                    UnifiedCardGroup {
                        ToolMonospacedPreviewRow(text: raw, emptyText: "No records to export.")
                    }
                }
            }
            .navigationTitle("RFC BIND Output")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { viewModel.showingRFCExport = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyToClipboard(raw, toast: "RFC Output Copied")
                    } label: {
                        Image(systemName: AppSymbol.copy)
                    }
                    .disabled(raw.isEmpty)
                    .accessibilityLabel("Copy RFC Output")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheetPageBackground()
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func benchmarkRow(_ item: DNSBenchmarkItem, rank: Int) -> some View {
        IconListRow(
            title: Text(verbatim: item.resolverName),
            subtitle: Text(verbatim: benchmarkSubtitle(item, rank: rank)),
            systemImage: AppSymbol.dnsRecords,
            tone: rank == 1 && item.isSuccess ? .success : nil
        ) {
            if let latency = item.latencyMs {
                CapsuleBadge(
                    text: Text("\(latency.formatted(.number.precision(.fractionLength(1)))) ms"),
                    tone: rank == 1 && item.isSuccess ? .success : .accent
                )
            } else {
                Text("Failed")
                    .capsuleBadge(.error)
            }
        }
        .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xxs)
        .contextMenu {
            Button {
                copyToClipboard(item.resolverIP, toast: "IP Copied")
            } label: {
                Label("Copy Resolver IP", systemImage: AppSymbol.copy)
            }
            if !item.resolvedRecords.isEmpty {
                Button {
                    copyToClipboard(item.resolvedRecords.joined(separator: "\n"), toast: "Record Data Copied")
                } label: {
                    Label("Copy Record Data", systemImage: AppSymbol.copy)
                }
            }
        }
    }

    private func benchmarkSubtitle(_ item: DNSBenchmarkItem, rank: Int) -> String {
        // Rank is the row order itself; the subtitle carries IP and first answer.
        guard let first = item.resolvedRecords.first else { return item.resolverIP }
        return "\(item.resolverIP) • \(first)"
    }

    /// DNS response codes worth naming; anything else is shown as its number.
    private func dnsStatusText(_ status: Int) -> Text {
        switch status {
        case 2: return Text("Server failure (SERVFAIL)")
        case 3: return Text("No such domain (NXDOMAIN)")
        case 5: return Text("Query refused (REFUSED)")
        default: return Text("DNS query failed with status \(status)")
        }
    }

    private func startQuery() {
        isFieldFocused = false
        Task { await performQuery() }
    }

    private func performQuery() async {
        if queryMode == .singleResolver {
            await viewModel.queryDNS()
        } else {
            await viewModel.runBenchmark()
        }
    }
}

// MARK: - DNSAnswerRowView

/// One DNS answer: type, TTL and owner name as the label (the owner differs from the query
/// along a CNAME chain), the data as the copyable value.
struct DNSAnswerRowView: View {
    let item: DNSAnswerItem

    private var ownerName: String {
        item.name.hasSuffix(".") ? String(item.name.dropLast()) : item.name
    }

    var body: some View {
        ToolKeyValueRow(
            label: Text(verbatim: "\(item.typeName) • TTL \(item.ttl)s\n\(ownerName)"),
            value: item.data,
            toast: "Record Data Copied"
        )
        .diagnosticToolRow()
    }
}
