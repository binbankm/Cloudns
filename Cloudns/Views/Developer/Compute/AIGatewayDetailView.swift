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
    @State private var showingDelete = false
    @State private var isDeleting = false
    @Environment(\.dismiss) private var dismiss

    let providers: [(id: String, name: String)] = [
        ("openai", "OpenAI"),
        ("anthropic", "Anthropic"),
        ("workers-ai", "Workers AI"),
        ("huggingface", "Hugging Face"),
        ("replicate", "Replicate")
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
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.ai,
                title: gateway.id,
                badges: [loggingBadge]
            )

            // MARK: - Overview

            UnifiedCardSection(title: "Overview") {
                UnifiedCardGroup {
                    if let created = gateway.createdOn, let date = DateFormatters.parseISO8601(created) {
                        LabeledValueRow(
                            title: "Created",
                            value: date.displayFormatted(date: .abbreviated, time: .omitted)
                        )
                        UnifiedCardDivider()
                    }
                    FeatureLinkRow(title: "Gateway Logs", icon: AppSymbol.auditLogs) {
                        AIGatewayLogsView(accountId: accountId, gatewayId: gateway.id)
                    }
                }
            }

            // MARK: - Universal AI Endpoint Generator

            UnifiedCardSection(
                title: Text("Universal AI Endpoint"),
                trailing: { EmptyView() },
                content: {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Provider", icon: AppSymbol.ai,
                            selection: selectedProvider,
                            options: providers.map { FeatureOption(value: $0.id, verbatim: $0.name) }
                        ) { selectedProvider = $0 }
                            .unifiedCardRow()

                        UnifiedCardDivider()

                        ToolCopyValueRow(
                            value: universalEndpoint, systemImage: AppSymbol.link,
                            toast: "Base URL Copied", copyMenuTitle: "Copy Base URL"
                        )
                        .unifiedCardRow()
                    }
                },
                footer: {
                    FeatureFooter(text: "Route requests through this endpoint to get caching, rate limiting, and analytics.")
                }
            )

            // MARK: - Integration Code Examples

            UnifiedCardSection(title: "Quick Integration Snippets") {
                UnifiedCardGroup {
                    Picker("Language", selection: $selectedCodeLanguage) {
                        Text("cURL").tag("curl")
                        Text("Python").tag("python")
                        Text("Node.js").tag("node")
                    }
                    .pickerStyle(.segmented)
                    .unifiedCardRow()
                    .onChange(of: selectedCodeLanguage) { _ in
                        HapticManager.impact(.light)
                    }

                    UnifiedCardDivider()

                    ScrollView(.horizontal) {
                        Text(verbatim: codeSnippet)
                            .font(DesignTokens.Typography.caption.monospaced())
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DesignTokens.Spacing.cardPadding)

                    UnifiedCardDivider()

                    FeatureButtonRow(title: "Copy Code", icon: AppSymbol.copy, trailing: { EmptyView() }) {
                        copyToClipboard(codeSnippet, toast: "Code Snippet Copied")
                    }
                }
            }

            UnifiedCardGroup {
                FeatureDestructiveRow(title: "Delete Gateway", icon: AppSymbol.delete, isRunning: isDeleting) {
                    showingDelete = true
                }
                .disabled(isDeleting)
            }
        }
        .navigationTitle("AI Gateway")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
            }
        }
        .confirmationDialog("Delete AI Gateway", isPresented: $showingDelete, titleVisibility: .visible) {
            Button("Delete '\(gateway.id)'", role: .destructive) {
                Task {
                    isDeleting = true
                    do {
                        try await AIService.shared.deleteAIGateway(accountId: accountId, id: gateway.id)
                        ToastManager.shared.showSuccess("Gateway Deleted")
                        HapticManager.notification(.success)
                        await onChanged?()
                        dismiss()
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Gateway")
                        HapticManager.notification(.error)
                    }
                    isDeleting = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete AI Gateway '\(gateway.id)'? Real-time logs and cached request data will be deleted.")
        }
        .sheet(isPresented: $showingEdit) {
            AIGatewayEditSheet(accountId: accountId, gatewayId: gateway.id, onSaved: onChanged) { saved in
                gateway = saved
            }
            .presentationDragIndicator(.visible)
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
