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
                detail: "Inspects an HTTP response's status, headers, cache state, and negotiated protocol."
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
                if let body = result.responseBody, !body.isEmpty {
                    Section {
                        ToolMonospacedPreviewRow(
                            text: String(body.prefix(4000)),
                            emptyText: "The response contained no body."
                        )
                    } header: {
                        Text("Response Body Preview")
                    } footer: {
                        FeatureFooter(text: "Body preview from the GET response.")
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a URL to see how Cloudflare's edge answers it and whether it was cached.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        // A response belongs to the URL and method it was fetched with.
        .onChange(of: viewModel.httpUrlInput) { _ in
            viewModel.httpResult = nil
            viewModel.errorMessage = nil
        }
        .onChange(of: viewModel.httpMethod) { _ in
            HapticManager.selection()
            viewModel.httpResult = nil
            viewModel.errorMessage = nil
        }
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
                    .disabled(result.headers.isEmpty)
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
        if result.httpVersion != nil || result.isHTTP3Supported {
            LabeledContent {
                HStack(spacing: 6) {
                    if let httpVersion = result.httpVersion {
                        CapsuleBadge(verbatim: httpVersion, tone: .accent)
                    }
                    // Alt-Svc only advertises HTTP/3; it is not proof it was negotiated.
                    if result.isHTTP3Supported && result.httpVersion?.lowercased() != "h3" {
                        CapsuleBadge("HTTP/3 Advertised", tone: .neutral)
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
        if let contentEncoding = result.contentEncoding {
            LabeledValueRow(title: "Content Encoding", value: contentEncoding, isTechnical: true)
        }
        LabeledValueRow(title: "Final URL", value: result.url, isTechnical: true)
    }

    @ViewBuilder
    private func headersRows(result: HTTPInspectionResult) -> some View {
        if result.headers.isEmpty {
            InlineEmptyRow("The response contained no headers.")
        }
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
