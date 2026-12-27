import SwiftUI

// MARK: - DNSPropagationView

/// DNS propagation: asks the public resolvers for a record and shows which already return the
/// expected value (or agree with the majority).
struct DNSPropagationView: View {
    @StateObject private var viewModel = DNSPropagationViewModel()
    @FocusState private var isFieldFocused: Bool
    @FocusState private var isExpectedValueFocused: Bool

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.propagationDomain.isEmpty {
                await viewModel.queryPropagation()
            }
        }) {
            ToolHeaderSection(
                tool: .dnsPropagation,
                detail: "Compares answers from six public resolvers to see whether a DNS change has spread."
            )
            UnifiedCardSection(title: "Propagation Target") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "example.com",
                        text: $viewModel.propagationDomain,
                        systemImage: AppSymbol.globeAmericas,
                        focus: $isFieldFocused,
                        onSubmit: runProbe
                    )
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    ToolMenuPickerRow(
                        title: "Record Type",
                        systemImage: AppSymbol.dnsRecords,
                        selection: $viewModel.propagationType,
                        options: viewModel.recordTypes
                    ) { type in
                        Text(verbatim: type)
                    }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Expected Value (Optional)",
                        icon: AppSymbol.target,
                        text: $viewModel.expectedValue,
                        isTechnical: true
                    )
                    .focused($isExpectedValueFocused)
                    .submitLabel(.search)
                    .onSubmit(runProbe)
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: "Probe DNS Propagation",
                        runningTitle: "Probing Global Edge…",
                        systemImage: AppSymbol.globeAmericas,
                        isRunning: viewModel.isLoading,
                        isDisabled: viewModel.propagationDomain.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: runProbe
                    )
                }
            }
            .disabled(viewModel.isLoading)

            if viewModel.isLoading && viewModel.propagationResult == nil {
                DiagnosticToolLoadingSection(message: "Querying Public Resolvers…")
            } else if let result = viewModel.propagationResult {
                UnifiedCardSection(
                    title: Text("Global Status"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            statusRows(result: result)
                        }
                    },
                    footer: {
                        if result.expectedValue == nil {
                            FeatureFooter(
                                text: "Without an expected value, resolvers are compared with the majority answer."
                            )
                        }
                    }
                )
                UnifiedCardSection(title: Text("Public Resolvers (\(result.nodes.count))")) {
                    UnifiedCardRows(items: result.nodes) { node in
                        nodeRow(node, majorityMode: result.expectedValue == nil)
                            .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xs)
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "After changing a DNS record, check here whether resolvers worldwide already return the new value.")
            }
        }
        .keyboardDismissible()
        // A propagation result belongs to the domain, type and expected value it probed.
        .onChange(of: viewModel.propagationDomain) { _ in clearResult() }
        .onChange(of: viewModel.propagationType) { _ in
            HapticManager.selection()
            clearResult()
        }
        .onChange(of: viewModel.expectedValue) { _ in clearResult() }
        .navigationTitle("DNS Propagation")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func runProbe() {
        isFieldFocused = false
        isExpectedValueFocused = false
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
            subtitle: nil,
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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            IconListRow(
                title: Text(verbatim: node.provider),
                subtitle: Text(verbatim: nodeSubtitle(node)),
                systemImage: AppSymbol.dnsRecords
            ) {
                nodeStatusBadge(node.status, majorityMode: majorityMode)
            }
            if node.resolvedRecords.isEmpty {
                InlineEmptyRow("No usable answer.")
                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            } else {
                ForEach(Array(node.resolvedRecords.enumerated()), id: \.offset) { _, record in
                    ToolCopyValueRow(
                        value: record,
                        toast: "Record Data Copied",
                        copyMenuTitle: "Copy Record Data"
                    )
                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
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
