import SwiftUI

// MARK: - HTTPHeaderInspectorView

/// HTTP inspector: status, CF-Cache-Status, CF-Ray, latency and all response headers of a URL.
struct HTTPHeaderInspectorView: View {
    @StateObject private var viewModel = HTTPHeaderInspectorViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .httpHeader,
                detail: "Inspects live Cloudflare Edge HTTP response status, CF-Ray, caching status & custom headers."
            )
            Section {
                ToolQueryField(
                    prompt: "https://example.com",
                    text: $viewModel.httpUrlInput,
                    systemImage: AppSymbol.link,
                    focus: $isFieldFocused,
                    onSubmit: performInspect
                )
                Picker("HTTP Method", selection: $viewModel.httpMethod) {
                    ForEach(viewModel.httpMethods, id: \.self) { method in
                        Text(verbatim: method).tag(method)
                    }
                }
                .pickerStyle(.segmented)
                ToolRunButton(
                    title: "Inspect Edge Response",
                    runningTitle: "Connecting Edge…",
                    systemImage: AppSymbol.produceArrow,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.httpUrlInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: performInspect
                )
            } header: {
                Text("Request Configuration")
            }

            if viewModel.isLoading && viewModel.httpResult == nil {
                Section {
                    ToolLoadingRow(message: "Inspecting Edge Response…")
                }
            } else if let result = viewModel.httpResult {
                Section("Edge Response Summary") {
                    edgeSummaryRows(result: result)
                }
                Section("Response Headers (\(result.headers.count))") {
                    headersRows(result: result)
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a URL to see how Cloudflare's edge answers it and whether it was cached.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            if !viewModel.httpUrlInput.isEmpty {
                await viewModel.inspectHTTP()
            }
        }
        .navigationTitle("HTTP & Cache Inspector")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let result = viewModel.httpResult {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        copyAllHeaders(result)
                    } label: {
                        Image(systemName: AppSymbol.copy)
                    }
                    .accessibilityLabel("Copy All Headers")
                }
            }
        }
    }

    private func performInspect() {
        isFieldFocused = false
        Task { await viewModel.inspectHTTP() }
    }

    // MARK: - Summary

    @ViewBuilder
    private func edgeSummaryRows(result: HTTPInspectionResult) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Text(verbatim: "\(result.statusCode)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(result.statusCode < 400 ? StatusTone.success.textColor : StatusTone.error.textColor)
                Text(verbatim: result.statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text("Status Code")
        }

        if let cache = result.cfCacheStatus {
            LabeledContent {
                cacheStatusBadge(cache)
            } label: {
                Text(verbatim: "CF-Cache-Status")
            }
        }
        if let ray = result.cfRay {
            LabeledValueRow(title: "CF-Ray ID", value: ray, isTechnical: true)
        }
        LabeledValueRow(
            title: "Response Time",
            value: "\(result.durationMs.formatted(.number.precision(.fractionLength(1)))) ms",
            isTechnical: true
        )
        if let httpVersion = result.httpVersion {
            LabeledContent {
                HStack(spacing: 6) {
                    CapsuleBadge(verbatim: httpVersion, tone: .accent)
                    if result.isHTTP3Supported {
                        CapsuleBadge("HTTP/3 (QUIC)", tone: .accent)
                    }
                }
            } label: {
                Text("HTTP Version")
            }
        }
        if let server = result.server {
            LabeledValueRow(title: "Server", value: server, isTechnical: true)
        }
        if let contentType = result.contentType {
            LabeledValueRow(title: "Content Type", value: contentType, isTechnical: true)
        }
        LabeledValueRow(title: "Final URL", value: result.url, isTechnical: true)
    }

    @ViewBuilder
    private func headersRows(result: HTTPInspectionResult) -> some View {
        ForEach(result.headers) { header in
            ToolKeyValueRow(
                label: Text(verbatim: header.key),
                value: header.value,
                toast: "Header Copied"
            )
        }
    }

    /// HIT is good, MISS/EXPIRED worth a look, everything else (DYNAMIC, BYPASS…) neutral.
    private func cacheStatusBadge(_ status: String) -> some View {
        let upper = status.uppercased()
        let tone: BadgeTone
        if upper.contains("HIT") {
            tone = .success
        } else if upper.contains("MISS") || upper.contains("EXPIRED") {
            tone = .warning
        } else {
            tone = .neutral
        }
        return CapsuleBadge(verbatim: upper, tone: tone)
    }

    private func copyAllHeaders(_ result: HTTPInspectionResult) {
        let text = result.headers.map { "\($0.key): \($0.value)" }.joined(separator: "\n")
        copyToClipboard(text, toast: "All Headers Copied")
    }
}
