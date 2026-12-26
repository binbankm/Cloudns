import SwiftUI

// MARK: - AIGatewayDetailView

// Apple HIG Compliant AI Gateway Endpoint & Code Generator

struct AIGatewayDetailView: View {
    let accountId: String
    /// Reloads the gateway list after an edit.
    var onChanged: (() async -> Void)?
    /// The values shown; replaced by the saved gateway after an edit (the list's copy is not observed here).
    @State private var gateway: AIGateway

    init(accountId: String, gateway: AIGateway, onChanged: (() async -> Void)? = nil) {
        self.accountId = accountId
        self.onChanged = onChanged
        _gateway = State(initialValue: gateway)
    }

    @State private var selectedProvider = "openai"
    @State private var selectedCodeLanguage = "curl"
    @State private var showingEdit = false

    let providers: [(id: String, name: String, icon: String)] = [
        ("openai", "OpenAI", AppSymbol.ai),
        ("anthropic", "Anthropic", AppSymbol.ai),
        ("workers-ai", "Workers AI", AppSymbol.workers),
        ("huggingface", "Hugging Face", AppSymbol.ai),
        ("replicate", "Replicate", AppSymbol.ai)
    ]

    private var loggingBadge: HeaderBadge {
        switch gateway.collectLogs {
        case true: return HeaderBadge("Logging Enabled", style: .status(.success))
        case false: return HeaderBadge("Logging Disabled", style: .status(.inactive))
        case nil: return HeaderBadge("Unknown", style: .neutral)
        }
    }

    private var universalEndpoint: String {
        "https://gateway.ai.cloudflare.com/v1/\(accountId)/\(gateway.id)/\(selectedProvider)"
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.ai,
                    title: gateway.id,
                    badges: [loggingBadge]
                )
                .cardListRow()
            }

            // MARK: - Overview

            if let created = gateway.createdOn, let date = DateFormatters.parseISO8601(created) {
                Section(header: Text("Gateway Overview")) {
                    LabeledValueRow(
                        title: "Created",
                        value: date.displayFormatted(date: .abbreviated, time: .omitted)
                    )
                }
            }

            Section {
                FeatureLinkRow(title: "Gateway Logs", icon: AppSymbol.auditLogs) {
                    AIGatewayLogsView(accountId: accountId, gatewayId: gateway.id)
                }
            }

            // MARK: - Universal AI Endpoint Generator

            Section(
                header: Text("Universal AI Endpoint"),
                footer: FeatureFooter(text: "Route requests through this endpoint to get caching, rate limiting, and analytics.")
            ) {
                Picker("Provider", selection: $selectedProvider) {
                    ForEach(providers, id: \.id) { p in
                        Label(p.name, systemImage: p.icon).tag(p.id)
                    }
                }
                .selectableMenuValue()
                .onChange(of: selectedProvider) { _ in
                    HapticManager.impact(.light)
                }

                ToolCopyValueRow(
                    value: universalEndpoint, systemImage: AppSymbol.link,
                    toast: "Base URL Copied", copyMenuTitle: "Copy Base URL"
                )
            }

            // MARK: - Integration Code Examples

            Section(header: Text("Quick Integration Snippets")) {
                Picker("Language", selection: $selectedCodeLanguage) {
                    Text("cURL").tag("curl")
                    Text("Python").tag("python")
                    Text("Node.js").tag("node")
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 2)
                .onChange(of: selectedCodeLanguage) { _ in
                    HapticManager.impact(.light)
                }

                VStack(alignment: .leading, spacing: 6) {
                    ScrollView(.horizontal) {
                        Text(verbatim: codeSnippet)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.primary)
                            .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)

                    Button {
                        copyToClipboard(codeSnippet, toast: "Code Snippet Copied")
                    } label: {
                        Label("Copy Code", systemImage: AppSymbol.copy)
                            .font(.caption.weight(.semibold))
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(gateway.id)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit) {
            AIGatewayEditSheet(accountId: accountId, gatewayId: gateway.id, onSaved: onChanged) { saved in
                gateway = saved
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var codeSnippet: String {
        if selectedProvider == "openai" {
            switch selectedCodeLanguage {
            case "curl":
                return """
                curl \(universalEndpoint)/chat/completions \\
                  -H "Content-Type: application/json" \\
                  -H "Authorization: Bearer $OPENAI_API_KEY" \\
                  -d '{
                    "model": "gpt-4o",
                    "messages": [{"role": "user", "content": "Hello via AI Gateway!"}]
                  }'
                """
            case "python":
                return """
                from openai import OpenAI

                client = OpenAI(
                    base_url="\(universalEndpoint)",
                    api_key=os.environ.get("OPENAI_API_KEY")
                )

                response = client.chat.completions.create(
                    model="gpt-4o",
                    messages=[{"role": "user", "content": "Hello!"}]
                )
                print(response.choices[0].message.content)
                """
            case "node":
                return """
                import OpenAI from "openai";

                const openai = new OpenAI({
                  baseURL: "\(universalEndpoint)",
                  apiKey: process.env.OPENAI_API_KEY,
                });

                const completion = await openai.chat.completions.create({
                  model: "gpt-4o",
                  messages: [{ role: "user", content: "Hello!" }],
                });
                console.log(completion.choices[0].message.content);
                """
            default: return ""
            }
        } else if selectedProvider == "anthropic" {
            switch selectedCodeLanguage {
            case "python":
                return """
                from anthropic import Anthropic

                client = Anthropic(
                    base_url="\(universalEndpoint)",
                    api_key=os.environ["ANTHROPIC_API_KEY"],
                )

                message = client.messages.create(
                    model="claude-3-5-sonnet-20241022",
                    max_tokens=1024,
                    messages=[{"role": "user", "content": "Hello via Gateway!"}],
                )
                print(message.content)
                """
            case "node":
                return """
                import Anthropic from "@anthropic-ai/sdk";

                const anthropic = new Anthropic({
                  baseURL: "\(universalEndpoint)",
                  apiKey: process.env.ANTHROPIC_API_KEY,
                });

                const message = await anthropic.messages.create({
                  model: "claude-3-5-sonnet-20241022",
                  max_tokens: 1024,
                  messages: [{ role: "user", content: "Hello via Gateway!" }],
                });
                console.log(message.content);
                """
            default:
                return """
                curl \(universalEndpoint)/v1/messages \\
                  -H "Content-Type: application/json" \\
                  -H "x-api-key: $ANTHROPIC_API_KEY" \\
                  -H "anthropic-version: 2023-06-01" \\
                  -d '{
                    "model": "claude-3-5-sonnet-20241022",
                    "max_tokens": 1024,
                    "messages": [{"role": "user", "content": "Hello via Gateway!"}]
                  }'
                """
            }
        } else {
            // Other providers have their own paths/payloads; only show the gateway
            // base URL instead of dressing another provider's request up as theirs.
            return """
            # Base URL for this provider through AI Gateway:
            # \(universalEndpoint)
            #
            # Append the provider's API path and use its usual
            # authentication header and request body.
            curl \(universalEndpoint)/<provider-path> \\
              -H "Content-Type: application/json" \\
              -H "Authorization: Bearer $PROVIDER_API_KEY" \\
              -d '<provider-request-body>'
            """
        }
    }
}
