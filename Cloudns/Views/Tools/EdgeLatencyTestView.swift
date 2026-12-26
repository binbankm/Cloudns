import SwiftUI

// MARK: - EdgeLatencyTestView

/// Edge latency: several HEAD probes to a host, with average, spread, jitter and loss.
struct EdgeLatencyTestView: View {
    @StateObject private var viewModel = EdgeLatencyViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .edgeLatency,
                detail: "Sends consecutive HTTP/HTTPS HEAD probes to measure edge latency, round-trip time jitter & packet consistency."
            )
            Section {
                ToolQueryField(
                    prompt: "https://example.com",
                    text: $viewModel.latencyHostInput,
                    systemImage: AppSymbol.Tool.latency,
                    focus: $isFieldFocused,
                    onSubmit: performTest
                )
                Stepper("Test Rounds: \(viewModel.latencyRounds)", value: $viewModel.latencyRounds, in: 3 ... 10)
                    .onChange(of: viewModel.latencyRounds) { _ in
                        HapticManager.selection()
                    }
                ToolRunButton(
                    title: "Start Latency & Jitter Benchmark",
                    runningTitle: "Testing Consecutive Pings…",
                    systemImage: AppSymbol.hyperdrive,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.latencyHostInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: performTest
                )
            } header: {
                Text("Target Host")
            }

            if viewModel.isLoading && viewModel.latencyResult == nil {
                Section {
                    ToolLoadingRow(message: "Testing Edge Latency…")
                }
            } else if let result = viewModel.latencyResult {
                Section("Latency & Jitter Summary") {
                    metricsRows(result: result)
                }
                if result.serverHeader != nil || result.isCloudflareEdge {
                    Section("Edge Protocol & Server") {
                        protocolRows(result: result)
                    }
                }
                Section("Round-by-Round Breakdown (\(result.pings.count))") {
                    roundsRows(result: result)
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a URL to measure how quickly its edge answers from where you are now.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            if !viewModel.latencyHostInput.isEmpty {
                await viewModel.testLatency()
            }
        }
        .navigationTitle("Edge Latency Test")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func performTest() {
        isFieldFocused = false
        Task { await viewModel.testLatency() }
    }

    // MARK: - Summary

    @ViewBuilder
    private func metricsRows(result: EdgeLatencyResult) -> some View {
        metricRow(
            "Average Latency",
            value: Text("\(milliseconds(result.avgMs)) ms"),
            tone: StatusTone.rating(result.avgMs, successBelow: 50, warningBelow: 120)
        )
        metricRow("Min / Max Latency", value: Text("\(milliseconds(result.minMs)) ms / \(milliseconds(result.maxMs)) ms"))
        metricRow(
            "Jitter",
            value: Text(verbatim: "±\(milliseconds(result.jitterMs)) ms"),
            tone: StatusTone.rating(result.jitterMs, successBelow: 10, warningBelow: 30)
        )
        metricRow(
            "Packet Loss",
            value: Text(result.packetLossPercent / 100.0, format: .percent.precision(.fractionLength(0))),
            tone: result.packetLossPercent == 0 ? .success : .error
        )
    }

    /// A "label — value" row whose value is colored by its rating, or secondary when unrated.
    private func metricRow(_ title: LocalizedStringKey, value: Text, tone: StatusTone? = nil) -> some View {
        LabeledContent {
            value
                .font(.subheadline.weight(tone == nil ? .regular : .semibold).monospacedDigit())
                .foregroundStyle(tone.map { AnyShapeStyle($0.textColor) } ?? AnyShapeStyle(.secondary))
        } label: {
            Text(title)
        }
    }

    private func milliseconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    // MARK: - Protocol

    @ViewBuilder
    private func protocolRows(result: EdgeLatencyResult) -> some View {
        if result.isCloudflareEdge {
            LabeledContent {
                CapsuleBadge("Cloudflare Edge", tone: .accent)
            } label: {
                Text("Network")
            }
        }
        if let server = result.serverHeader, !server.isEmpty {
            LabeledValueRow(title: "Server Banner", value: server, isTechnical: true)
        }
    }

    // MARK: - Rounds

    @ViewBuilder
    private func roundsRows(result: EdgeLatencyResult) -> some View {
        ForEach(result.pings) { ping in
            LabeledContent {
                if ping.isSuccess {
                    Text("\(milliseconds(ping.latencyMs)) ms • HTTP \(ping.httpStatus)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(StatusTone.rating(ping.latencyMs, successBelow: 50, warningBelow: 120).textColor)
                } else {
                    Text("Failed")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(StatusTone.error.textColor)
                }
            } label: {
                Text("Round \(ping.id)")
            }
        }
    }
}
