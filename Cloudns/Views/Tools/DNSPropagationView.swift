import SwiftUI

// MARK: - DNSPropagationView

/// DNS propagation: asks the public resolvers for a record and shows which already return the
/// expected value (or agree with the majority).
struct DNSPropagationView: View {
    @StateObject private var viewModel = DNSPropagationViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .dnsPropagation,
                detail: "Compares answers from six public resolvers to see whether a DNS change has spread."
            )
            Section {
                ToolQueryField(
                    prompt: "example.com",
                    text: $viewModel.propagationDomain,
                    systemImage: AppSymbol.globeAmericas,
                    focus: $isFieldFocused,
                    onSubmit: runProbe
                )
                ToolMenuPickerRow(
                    title: "Record Type",
                    systemImage: AppSymbol.dnsRecords,
                    selection: $viewModel.propagationType,
                    options: viewModel.recordTypes
                ) { type in
                    Text(verbatim: type)
                }
                LabeledFormField(
                    title: "Expected Value (Optional)",
                    icon: AppSymbol.target,
                    text: $viewModel.expectedValue,
                    isTechnical: true
                )
                ToolRunButton(
                    title: "Probe Worldwide DNS Propagation",
                    runningTitle: "Probing Global Edge…",
                    systemImage: AppSymbol.antenna,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.propagationDomain.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: runProbe
                )
            } header: {
                Text("Propagation Target")
            }

            if viewModel.isLoading && viewModel.propagationResult == nil {
                Section {
                    ToolLoadingRow(message: "Querying Public Resolvers…")
                }
            } else if let result = viewModel.propagationResult {
                Section {
                    statusRows(result: result)
                } header: {
                    Text("Global Status")
                } footer: {
                    FeatureFooter(
                        text: result.expectedValue == nil
                            ? "Without an expected value, resolvers are compared with the majority answer."
                            : "Compared with the expected value you entered."
                    )
                }
                Section("Public Resolvers (\(result.nodes.count))") {
                    ForEach(result.nodes) { node in
                        nodeRow(node, majorityMode: result.expectedValue == nil)
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "After changing a DNS record, check here whether resolvers worldwide already return the new value.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        // A propagation result belongs to the domain, type and expected value it probed.
        .onChange(of: viewModel.propagationDomain) { _ in clearResult() }
        .onChange(of: viewModel.propagationType) { _ in
            HapticManager.selection()
            clearResult()
        }
        .onChange(of: viewModel.expectedValue) { _ in clearResult() }
        .refreshable {
            if !viewModel.propagationDomain.isEmpty {
                await viewModel.queryPropagation()
            }
        }
        .navigationTitle("DNS Propagation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runProbe() {
        isFieldFocused = false
        Task { await viewModel.queryPropagation() }
    }

    private func clearResult() {
        viewModel.propagationResult = nil
        viewModel.errorMessage = nil
    }

    // MARK: - Status

    @ViewBuilder
    private func statusRows(result: DNSPropagationResult) -> some View {
        let tone = StatusTone.rating(Double(result.propagationPercent), successAtLeast: 100, warningAtLeast: 50)
        // Without an expected value the percent is agreement with the majority, not proof
        // that a change has propagated; label it as what it is.
        let title: Text = result.expectedValue == nil
            ? Text(verbatim: "\(result.propagationPercent)% ") + Text("Agreeing with Majority")
            : Text(verbatim: "\(result.propagationPercent)% ") + Text("Synchronized")
        ToolMeterRow(
            title: title,
            subtitle: result.expectedValue == nil ? Text("Majority Agreement") : Text("Propagation Score"),
            systemImage: AppSymbol.Tool.propagation,
            tone: tone,
            progress: Double(result.propagationPercent) / 100
        ) {
            CapsuleBadge(
                text: Text("\(result.matchedCount)/\(result.nodes.count) Nodes"),
                tone: result.propagationPercent >= 100 ? .success : (result.propagationPercent >= 50 ? .warning : .error)
            )
        }
    }

    // MARK: - Nodes

    private func nodeRow(_ node: DNSPropagationNode, majorityMode: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            IconListRow(
                title: Text(verbatim: node.provider),
                subtitle: Text(verbatim: nodeSubtitle(node)),
                systemImage: AppSymbol.dnsRecords
            ) {
                nodeStatusBadge(node.status, majorityMode: majorityMode)
            }
            if node.resolvedRecords.isEmpty {
                InlineEmptyRow("No usable answer.")
                    .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            } else {
                ForEach(Array(node.resolvedRecords.enumerated()), id: \.offset) { _, record in
                    ToolCopyValueRow(
                        value: record,
                        toast: "Record Data Copied",
                        copyMenuTitle: "Copy Resolved IPs"
                    )
                    .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func nodeSubtitle(_ node: DNSPropagationNode) -> String {
        guard let latency = node.latencyMs else { return node.endpointHost }
        let formatted = latency.formatted(.number.precision(.fractionLength(1)))
        return "\(node.endpointHost) • \(formatted) ms"
    }

    @ViewBuilder
    private func nodeStatusBadge(_ status: DNSPropagationNode.NodeStatus, majorityMode: Bool) -> some View {
        switch status {
        case .matched:
            if majorityMode {
                Text("Majority")
                    .capsuleBadge(.success)
            } else {
                Text("Matched")
                    .capsuleBadge(.success)
            }
        case .divergent:
            if majorityMode {
                Text("Differs")
                    .capsuleBadge(.warning)
            } else {
                Text("Mismatch")
                    .capsuleBadge(.warning)
            }
        case .failed:
            Text("Failed")
                .capsuleBadge(.error)
        }
    }
}
