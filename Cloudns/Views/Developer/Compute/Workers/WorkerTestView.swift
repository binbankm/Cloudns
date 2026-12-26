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

    var body: some View {
        List {
            // MARK: - Target URL & Method

            Section {
                FeaturePickerRow(
                    title: "HTTP Method", icon: AppSymbol.send, settingId: nil,
                    selection: viewModel.selectedMethod,
                    options: viewModel.methods.map { FeatureOption(value: $0, title: LocalizedStringKey($0)) }
                ) { method in
                    viewModel.selectedMethod = method
                }

                ToolQueryField(
                    prompt: "Target URL", text: $viewModel.targetUrl,
                    systemImage: AppSymbol.link, focus: $isFieldFocused
                ) {}

                ToolPresetChips(
                    presets: ["/", "/api", "/health", "/json"],
                    selected: URLComponents(string: viewModel.targetUrl)?.path
                ) { path in
                    applyQuickPath(path)
                }
            } header: {
                Text("Request Configuration")
            }

            // MARK: - Request Payload (if POST/PUT/PATCH)

            if viewModel.selectedMethod == "POST" || viewModel.selectedMethod == "PUT" || viewModel.selectedMethod == "PATCH" {
                Section {
                    TextEditor(text: $viewModel.requestBody)
                        .font(.caption.monospacedDigit())
                        .frame(minHeight: 90)
                } header: {
                    Text("Request Body (JSON)")
                } footer: {
                    FeatureFooter(text: "Custom JSON payload sent in the HTTP request body.")
                }
            }

            // MARK: - Dispatch Action

            Section {
                ToolRunButton(
                    title: "Send Test Request", systemImage: AppSymbol.send,
                    isRunning: viewModel.isTesting,
                    isDisabled: viewModel.targetUrl.isEmpty
                ) {
                    isFieldFocused = false
                    Task { await viewModel.executeDispatch() }
                }
            }

            // MARK: - Response Display

            if let status = viewModel.responseStatusCode {
                Section {
                    HStack {
                        Text("HTTP Status")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        let statusText = [String(status), viewModel.responseStatusText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                        // 2xx success, 3xx warning (redirect), 4xx/5xx error.
                        let tone: BadgeTone = (200 ... 299).contains(status)
                            ? .success
                            : ((300 ... 399).contains(status) ? .warning : .error)
                        Text(verbatim: statusText)
                            .capsuleBadge(tone)
                    }

                    if let dur = viewModel.responseDurationMs {
                        HStack {
                            Text("Latency / Time")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(dur.formatted(.number.precision(.fractionLength(1)))) ms")
                                .capsuleBadge(.neutral)
                        }
                    }
                } header: {
                    Text("Response Status")
                }

                if !viewModel.responseHeaders.isEmpty {
                    Section(header: Text("Response Headers (\(viewModel.responseHeaders.count))")) {
                        ForEach(viewModel.responseHeaders) { header in
                            LabeledContent {
                                Text(verbatim: header.value)
                                    .font(.caption.monospaced())
                                    .displayValue()
                                    .multilineTextAlignment(.trailing)
                                    .textSelection(.enabled)
                            } label: {
                                Text(verbatim: header.key)
                                    .font(.caption.monospaced())
                            }
                        }
                    }
                }

                if let body = viewModel.responseBody, !body.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(body)
                                .font(.caption.monospacedDigit())
                                .padding(8)
                                .textSelection(.enabled)
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } header: {
                        HStack {
                            Text("Response Payload")
                            Spacer()
                            Button {
                                copyToClipboard(body, toast: "Response Copied")
                            } label: {
                                Label("Copy", systemImage: AppSymbol.copy)
                                    .font(.caption)
                            }
                        }
                    }
                }
            } else if let err = viewModel.errorMessage {
                PlanAwareErrorSection(message: err)
            } else {
                FeatureHintSection(
                    summary: "Ready to Probe Worker",
                    detail: "Send live HTTP requests directly from your device to test edge routing, response headers, and latency in real time."
                )
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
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
                .disabled(viewModel.targetUrl.isEmpty)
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
        const data = await response.json();
        console.log(data);
        """
    }

    private func applyQuickPath(_ path: String) {
        if let url = URL(string: viewModel.targetUrl) {
            var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            comps?.path = path
            if let newUrl = comps?.url?.absoluteString {
                viewModel.targetUrl = newUrl
            }
        }
    }
}
