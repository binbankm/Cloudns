import SwiftUI

// MARK: - HTTPHeaderInspectorView

/// HTTP inspector: status, CF-Cache-Status, CF-Ray, latency and all response headers of a URL.
struct HTTPHeaderInspectorView: View {
    @StateObject private var viewModel = HTTPHeaderInspectorViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.httpUrlInput.isEmpty {
                await viewModel.inspectHTTP()
            }
        }) {
            ToolHeaderSection(
                tool: .httpHeader,
                detail: "Inspects an HTTP response's status, headers, cache state, and negotiated protocol."
            )
            UnifiedCardSection(title: "Request Configuration") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "https://example.com",
                        text: $viewModel.httpUrlInput,
                        systemImage: AppSymbol.link,
                        focus: $isFieldFocused,
                        onSubmit: performInspect
                    )
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    Picker("HTTP Method", selection: $viewModel.httpMethod) {
                        ForEach(viewModel.httpMethods, id: \.self) { method in
                            Text(verbatim: method).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)
                    .unifiedCardRow()
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: "Inspect Edge Response",
                        runningTitle: "Connecting Edge…",
                        systemImage: AppSymbol.produceArrow,
                        isRunning: viewModel.isLoading,
                        isDisabled: viewModel.httpUrlInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: performInspect
                    )
                }
            }
            .disabled(viewModel.isLoading)

            if viewModel.isLoading && viewModel.httpResult == nil {
                DiagnosticToolLoadingSection(message: "Inspecting Edge Response…")
            } else if let result = viewModel.httpResult {
                UnifiedCardSection(title: "Edge Response Summary") {
                    UnifiedCardGroup {
                        edgeSummaryRows(result: result)
                    }
                }
                if !remainingHeaders(result).isEmpty {
                    UnifiedCardSection(title: Text("Other Headers (\(remainingHeaders(result).count))")) {
                        UnifiedCardGroup {
                            headersRows(result: result)
                        }
                    }
                }
                if let body = result.responseBody, !body.isEmpty {
                    UnifiedCardSection(
                        title: Text("Response Body Preview"),
                        trailing: { EmptyView() },
                        content: {
                            UnifiedCardGroup {
                                ToolMonospacedPreviewRow(
                                    text: body.count > 4000 ? String(body.prefix(4000)) + "\n…" : body,
                                    emptyText: "The response contained no body."
                                )
                            }
                        },
                        footer: {
                            FeatureFooter(text: "Body preview from the GET response.")
                        }
                    )
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a URL to see how Cloudflare's edge answers it and whether it was cached.")
            }
        }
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
            HStack(spacing: DesignTokens.Spacing.sm) {
                Text(verbatim: "\(result.statusCode)")
                    .font(DesignTokens.Typography.callout.weight(DesignTokens.Weight.bold).monospacedDigit())
                    .foregroundStyle(
                        result.statusCode < 300
                            ? StatusTone.success.textColor
                            : result.statusCode < 400
                            ? Color.secondary
                            : StatusTone.error.textColor
                    )
                Text(verbatim: result.statusText)
                    .font(DesignTokens.Typography.callout)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text("Status Code")
        }
        .unifiedCardRow()

        if let cache = result.cfCacheStatus {
            UnifiedCardDivider()
            LabeledContent {
                cacheStatusBadge(cache)
            } label: {
                Text(verbatim: "CF-Cache-Status")
            }
            .unifiedCardRow()
        }
        if let ray = result.cfRay {
            UnifiedCardDivider()
            LabeledValueRow(title: "CF-Ray ID", value: ray, isTechnical: true)
        }
        UnifiedCardDivider()
        LabeledValueRow(
            title: "Response Time",
            value: "\(result.durationMs.formatted(.number.precision(.fractionLength(1)))) ms",
            isTechnical: true
        )
        if result.httpVersion != nil || result.isHTTP3Supported {
            UnifiedCardDivider()
            LabeledContent {
                HStack(spacing: DesignTokens.Spacing.sm) {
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
            .unifiedCardRow()
        }
        if let server = result.server {
            UnifiedCardDivider()
            LabeledValueRow(title: "Server", value: server, isTechnical: true)
        }
        if let contentType = result.contentType {
            UnifiedCardDivider()
            LabeledValueRow(title: "Content Type", value: contentType, isTechnical: true)
        }
        if let contentEncoding = result.contentEncoding {
            UnifiedCardDivider()
            LabeledValueRow(title: "Content Encoding", value: contentEncoding, isTechnical: true)
        }
        UnifiedCardDivider()
        LabeledValueRow(title: "Final URL", value: result.url, isTechnical: true)
    }

    /// Headers already presented in the summary are not repeated below;
    /// "Copy All Headers" still copies every header.
    private func remainingHeaders(_ result: HTTPInspectionResult) -> [HTTPHeaderItem] {
        let shown: Set<String> = ["cf-cache-status", "cf-ray", "server", "content-type", "content-encoding"]
        return result.headers.filter { !shown.contains($0.key.lowercased()) }
    }

    @ViewBuilder
    private func headersRows(result: HTTPInspectionResult) -> some View {
        ForEach(Array(remainingHeaders(result).enumerated()), id: \.element.id) { index, header in
            if index > 0 {
                UnifiedCardDivider()
            }
            ToolKeyValueRow(
                label: Text(verbatim: header.key),
                value: header.value,
                toast: "Header Copied"
            )
            .diagnosticToolRow()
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
