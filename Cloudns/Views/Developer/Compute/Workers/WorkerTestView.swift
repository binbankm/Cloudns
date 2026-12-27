import SwiftUI

// MARK: - WorkerTestView

// Apple HIG Compliant Edge Request Dispatcher, Payload Tester & cURL Generator

struct WorkerTestView: View {
    let scriptName: String
    let initialRoute: String?
    var workersDevURL: String?
    @StateObject private var viewModel: WorkerTesterViewModel
    @FocusState private var isFieldFocused: Bool

    init(scriptName: String, initialRoute: String? = nil, workersDevURL: String? = nil) {
        self.scriptName = scriptName
        self.initialRoute = initialRoute
        self.workersDevURL = workersDevURL
        _viewModel = StateObject(
            wrappedValue: WorkerTesterViewModel(
                scriptName: scriptName, initialRoute: initialRoute, workersDevURL: workersDevURL
            )
        )
    }

    private var isValidTargetURL: Bool {
        let trimmed = viewModel.targetUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        return url.host != nil
    }

    var body: some View {
        UnifiedCardPage {
            // MARK: - Target URL & Method

            UnifiedCardSection(title: "Request Configuration") {
                UnifiedCardGroup {
                    FeaturePickerRow(
                        title: "HTTP Method", icon: AppSymbol.send, settingId: nil,
                        selection: viewModel.selectedMethod,
                        options: viewModel.methods.map { FeatureOption(value: $0, title: LocalizedStringKey($0)) }
                    ) { method in
                        viewModel.selectedMethod = method
                    }

                    UnifiedCardDivider()

                    ToolQueryField(
                        prompt: "Target URL", text: $viewModel.targetUrl,
                        systemImage: AppSymbol.link, focus: $isFieldFocused
                    ) {}
                        .unifiedCardRow()

                    UnifiedCardDivider()

                    ToolPresetChips(
                        presets: ["/", "/api", "/health", "/json"],
                        selected: URLComponents(string: viewModel.targetUrl)?.path
                    ) { path in
                        applyQuickPath(path)
                    }
                    .unifiedCardRow()
                }
            }

            // MARK: - Request Payload (if POST/PUT/PATCH)

            if viewModel.selectedMethod == "POST" || viewModel.selectedMethod == "PUT" || viewModel.selectedMethod == "PATCH" {
                UnifiedCardSection(
                    title: Text("Request Body (JSON)"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            TextEditor(text: $viewModel.requestBody)
                                .font(DesignTokens.Typography.caption.monospacedDigit())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                                .padding(DesignTokens.Spacing.cardPadding)
                        }
                    },
                    footer: {
                        FeatureFooter(text: "Custom JSON payload sent in the HTTP request body.")
                    }
                )
            }

            // MARK: - Dispatch Action

            UnifiedCardGroup {
                ToolRunButton(
                    title: "Send Test Request", systemImage: AppSymbol.send,
                    isRunning: viewModel.isTesting,
                    isDisabled: !isValidTargetURL,
                    disabledHint: "Enter a target URL to send the test request."
                ) {
                    isFieldFocused = false
                    Task { await viewModel.executeDispatch() }
                }
            }

            // MARK: - Response Display

            if let status = viewModel.responseStatusCode {
                UnifiedCardSection(title: "Response Status") {
                    UnifiedCardGroup {
                        LabeledContent {
                            let statusText = [String(status), viewModel.responseStatusText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                            // 2xx success, 3xx warning (redirect), 4xx/5xx error.
                            let tone: BadgeTone = (200 ... 299).contains(status)
                                ? .success
                                : ((300 ... 399).contains(status) ? .warning : .error)
                            Text(verbatim: statusText)
                                .capsuleBadge(tone)
                        } label: {
                            FeatureRowLabel(title: "HTTP Status", icon: AppSymbol.info)
                        }
                        .unifiedCardRow()

                        if let dur = viewModel.responseDurationMs {
                            UnifiedCardDivider()
                            LabeledContent {
                                Text("\(dur.formatted(.number.precision(.fractionLength(1)))) ms")
                                    .capsuleBadge(.neutral)
                            } label: {
                                FeatureRowLabel(title: "Latency / Time", icon: AppSymbol.timer)
                            }
                            .unifiedCardRow()
                        }
                    }
                }

                if !viewModel.responseHeaders.isEmpty {
                    UnifiedCardSection(title: Text("Response Headers (\(viewModel.responseHeaders.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(viewModel.responseHeaders.enumerated()), id: \.element.id) { index, header in
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                                    Text(verbatim: header.key)
                                        .font(DesignTokens.Typography.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(verbatim: header.value)
                                        .font(DesignTokens.Typography.caption.monospaced())
                                        .displayValue()
                                        .fixedSize(horizontal: false, vertical: true)
                                        .textSelection(.enabled)
                                }
                                .unifiedCardRow()
                                if index < viewModel.responseHeaders.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }

                UnifiedCardSection(title: "Response Payload") {
                    if let body = viewModel.responseBody, !body.isEmpty {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.headerToContent) {
                            ScrollView(.horizontal, showsIndicators: true) {
                                Text(verbatim: body)
                                    .font(DesignTokens.Typography.caption.monospaced())
                                    .padding(DesignTokens.Spacing.cardPadding)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .adaptiveCardSurface()

                            UnifiedCardGroup {
                                FeatureButtonRow(title: "Copy Response", icon: AppSymbol.copy, trailing: { EmptyView() }) {
                                    copyToClipboard(body, toast: "Response Copied")
                                }
                            }
                        }
                    } else {
                        UnifiedCardGroup {
                            InlineEmptyRow("Empty response body.").unifiedCardRow()
                        }
                    }
                }
            } else if let err = viewModel.errorMessage {
                UnifiedCardGroup {
                    PlanAwareErrorSection.Row(message: err)
                }
            } else {
                FeatureHintSection(
                    summary: "Ready to Probe Worker",
                    detail: "Send live HTTP requests directly from your device to test edge routing, response headers, and latency in real time."
                )
            }
        }
        .keyboardDismissible()
        .navigationTitle("Test Dispatch")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        let curl = generateCurlCommand()
                        copyToClipboard(curl, toast: "cURL Command Copied")
                    } label: {
                        Label("Copy as cURL", systemImage: AppSymbol.copy)
                    }

                    Button {
                        let fetchCode = generateFetchCode()
                        copyToClipboard(fetchCode, toast: "Fetch Code Copied")
                    } label: {
                        Label("Copy as Fetch (TS)", systemImage: AppSymbol.copy)
                    }
                } label: {
                    Image(systemName: AppSymbol.share)
                }
                .disabled(!isValidTargetURL)
                .accessibilityLabel("Export Request")
            }
        }
    }

    /// Single-quoted shell literal; embedded single quotes use the standard '\'' escape.
    private func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func generateCurlCommand() -> String {
        var parts: [String] = ["curl -X \(viewModel.selectedMethod) \(shellQuoted(viewModel.targetUrl))"]
        if viewModel.selectedMethod == "POST" || viewModel.selectedMethod == "PUT" || viewModel.selectedMethod == "PATCH" {
            parts.append("-H 'Content-Type: application/json'")
            if !viewModel.requestBody.isEmpty {
                parts.append("-d \(shellQuoted(viewModel.requestBody))")
            }
        }
        return parts.joined(separator: " \\\n  ")
    }

    private func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let encoded = String(data: data, encoding: .utf8) else { return "''" }
        return String(encoded.dropFirst().dropLast())
    }

    private func generateFetchCode() -> String {
        var options: [String] = ["method: '\(viewModel.selectedMethod)'"]
        if viewModel.selectedMethod == "POST" || viewModel.selectedMethod == "PUT" || viewModel.selectedMethod == "PATCH" {
            options.append("headers: { 'Content-Type': 'application/json' }")
            if !viewModel.requestBody.isEmpty {
                // Only embed as JSON when it really is JSON; otherwise a string literal,
                // so invalid input never produces syntactically broken code.
                if let data = viewModel.requestBody.data(using: .utf8),
                   (try? JSONSerialization.jsonObject(with: data)) != nil {
                    options.append("body: JSON.stringify(\(viewModel.requestBody))")
                } else if let encoded = try? JSONSerialization.data(withJSONObject: [viewModel.requestBody]),
                          let literal = String(data: encoded, encoding: .utf8) {
                    options.append("body: \(String(literal.dropFirst().dropLast()))")
                }
            }
        }
        return """
        const response = await fetch(\(jsStringLiteral(viewModel.targetUrl)), {
          \(options.joined(separator: ",\n  "))
        });
        console.log(response.status, await response.text());
        """
    }

    private func applyQuickPath(_ path: String) {
        let trimmed = viewModel.targetUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed), comps.host != nil else { return }
        comps.path = path
        comps.query = nil
        comps.fragment = nil
        if let newUrl = comps.url?.absoluteString {
            viewModel.targetUrl = newUrl
        }
    }
}
