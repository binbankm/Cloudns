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
                Picker("Record Type", selection: $viewModel.propagationType) {
                    ForEach(viewModel.recordTypes, id: \.self) { type in
                        Text(verbatim: type).tag(type)
                    }
                }
                .pickerStyle(.menu)
                .selectableMenuValue()
                LabeledFormField(
                    title: "Expected Value (Optional)",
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
                Section("Global Status") {
                    statusRows(result: result)
                }
                Section("Public Resolvers (\(result.nodes.count))") {
                    ForEach(result.nodes) { node in
                        nodeRow(node)
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "After changing a DNS record, check here whether resolvers worldwide already return the new value.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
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

    // MARK: - Status

    @ViewBuilder
    private func statusRows(result: DNSPropagationResult) -> some View {
        let tone = StatusTone.rating(Double(result.propagationPercent), successAtLeast: 100, warningAtLeast: 50)
        VStack(alignment: .leading, spacing: 8) {
            IconListRow(
                title: Text(verbatim: "\(result.propagationPercent)% ") + Text("Synchronized"),
                subtitle: Text("Propagation Score"),
                systemImage: AppSymbol.Tool.propagation,
                tone: tone
            ) {
                CapsuleBadge(
                    text: Text("\(result.matchedCount)/\(result.nodes.count) Nodes"),
                    tone: result.propagationPercent >= 100 ? .success : .warning
                )
            }
            ProgressView(value: Double(result.propagationPercent) / 100)
                .tint(tone.fillColor)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Nodes

    private func nodeRow(_ node: DNSPropagationNode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IconListRow(
                title: Text(verbatim: node.provider),
                subtitle: Text(verbatim: node.endpointHost),
                systemImage: AppSymbol.dnsRecords
            ) {
                nodeStatusBadge(node.status)
            }
            if !node.resolvedRecords.isEmpty {
                Text(verbatim: node.resolvedRecords.joined(separator: ", "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }
            if let latency = node.latencyMs {
                Text("Latency: \(latency.formatted(.number.precision(.fractionLength(1)))) ms")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            if !node.resolvedRecords.isEmpty {
                Button {
                    copyToClipboard(node.resolvedRecords.joined(separator: ", "), toast: "IPs Copied")
                } label: {
                    Label("Copy Resolved IPs", systemImage: AppSymbol.copy)
                }
            }
        }
    }

    @ViewBuilder
    private func nodeStatusBadge(_ status: DNSPropagationNode.NodeStatus) -> some View {
        switch status {
        case .matched:
            Text("Matched")
                .capsuleBadge(.success)
        case .divergent:
            Text("Mismatch")
                .capsuleBadge(.warning)
        case .failed:
            Text("Failed")
                .capsuleBadge(.error)
        }
    }
}
