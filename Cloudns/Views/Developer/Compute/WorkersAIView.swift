import SwiftUI

// MARK: - WorkersAIView

// Apple HIG Compliant Cloudflare Workers AI Catalog & Playground

struct WorkersAIView: View {
    let accountId: String
    @StateObject private var viewModel: WorkersAIViewModel
    @State private var selectedModelForPlayground: AIModel?

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: WorkersAIViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchModels() }) {
            FeatureHintSection(summary: "Serverless LLM & vision model inference")
            if !viewModel.filteredModels.isEmpty {
                ForEach(viewModel.groupedModels.keys.sorted(), id: \.self) { taskName in
                    if let list = viewModel.groupedModels[taskName], !list.isEmpty {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.headerToContent) {
                            categoryHeader(taskName, count: list.count)
                                .padding(.horizontal, DesignTokens.Spacing.xs)
                            UnifiedCardGroup {
                                ForEach(Array(list.enumerated()), id: \.element.id) { index, model in
                                    Button {
                                        HapticManager.selection()
                                        selectedModelForPlayground = model
                                    } label: {
                                        HStack(spacing: DesignTokens.Spacing.md) {
                                            modelRow(model)
                                            RowChevron()
                                        }
                                        .unifiedCardRow()
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.primary)
                                    .contextMenu {
                                        Button {
                                            copyToClipboard(model.modelPath, toast: "Model Path Copied")
                                        } label: {
                                            Label("Copy Model Path", systemImage: AppSymbol.copy)
                                        }

                                        Button {
                                            selectedModelForPlayground = model
                                        } label: {
                                            Label("Open Playground", systemImage: AppSymbol.resume)
                                        }
                                    }
                                    if index < list.count - 1 {
                                        UnifiedCardDivider()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search AI Models"
        )
        .navigationTitle("Workers AI")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedModelForPlayground) { model in
            WorkersAIPlaygroundSheetView(viewModel: viewModel, model: model)
                .presentationDragIndicator(.visible)
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading AI Models…",
            isEmpty: viewModel.hasFetchedData && viewModel.models.isEmpty,
            emptyTitle: "No Models Found",
            emptySystemImage: AppSymbol.ai,
            emptyDescription: "Unable to retrieve Workers AI model catalog.",
            emptyActionTitle: "Retry",
            emptyAction: { Task { await viewModel.fetchModels() } },
            isSearchEmpty: viewModel.hasFetchedData && viewModel.filteredModels.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: (viewModel.hasFetchedData && viewModel.models.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchModels() } }
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchModels()
            }
        }
    }

    @ViewBuilder
    private func categoryHeader(_ rawName: String, count: Int) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: ListRowIcon.outline(of: iconForTask(rawName)))
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            Text(localizedTaskName(rawName))
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.secondary)

            Spacer()

            Text("\(count)")
                .monospacedDigit()
                .capsuleBadge(.neutral)
        }
    }

    @ViewBuilder
    private func modelRow(_ model: AIModel) -> some View {
        IconListRow(
            title: Text(verbatim: model.shortName),
            subtitle: modelDescription(model),
            systemImage: iconForTask(model.taskName)
        ) {
            if let vendor = vendorFromModel(model) {
                Text(verbatim: vendor)
                    .capsuleBadge(.neutral)
            }
        }
    }

    private func modelDescription(_ model: AIModel) -> Text? {
        guard let desc = model.description, !desc.isEmpty else { return nil }
        return Text(verbatim: desc)
    }

    private func vendorFromModel(_ model: AIModel) -> String? {
        let parts = model.modelPath.split(separator: "/")
        guard parts.count >= 2 else { return nil }
        let raw = String(parts[parts.count - 2]).lowercased()
        guard raw != "@cf" else { return nil }
        // Brand casing the API path does not carry ("openai" -> "OpenAI",
        // not "Openai"; "baai" -> "BAAI", not "Baai").
        let brands = [
            "openai": "OpenAI", "baai": "BAAI", "deepseek": "DeepSeek",
            "stabilityai": "Stability AI", "huggingface": "Hugging Face",
            "black-forest-labs": "Black Forest Labs", "nvidia": "NVIDIA",
            "ibm": "IBM", "ai21": "AI21", "qwen": "Qwen", "meta": "Meta",
            "google": "Google", "microsoft": "Microsoft", "mistral": "Mistral",
            "anthropic": "Anthropic", "replicate": "Replicate"
        ]
        if let brand = brands[raw] { return brand }
        return raw.split(separator: "-").map { String($0).capitalized }.joined(separator: " ")
    }

    private func localizedTaskName(_ raw: String) -> LocalizedStringKey {
        let lower = raw.lowercased()
        if lower.contains("speech") || lower.contains("audio") {
            return "Speech Recognition & Audio"
        } else if lower.contains("text-generation") || lower.contains("generation") {
            return "Text Generation (LLM)"
        } else if lower.contains("image") || lower.contains("vision") {
            return "Image & Vision Generation"
        } else if lower.contains("embed") {
            return "Vector Embeddings"
        } else if lower.contains("translation") {
            return "Translation"
        } else if lower.contains("classification") {
            return "Classification"
        }
        return LocalizedStringKey(raw.capitalized)
    }

    private func iconForTask(_ task: String) -> String {
        let lower = task.lowercased()
        // Most specific first: "Text Embeddings", "Text-to-Image" and "Translation" also contain "text".
        if lower.contains("speech") || lower.contains("audio") {
            return AppSymbol.waveform
        } else if lower.contains("embed") {
            return AppSymbol.embedding
        } else if lower.contains("image") {
            return AppSymbol.image
        } else if lower.contains("translation") {
            return AppSymbol.translate
        } else if lower.contains("text") || lower.contains("generation") {
            return AppSymbol.chat
        }
        return AppSymbol.sparkles
    }
}

// MARK: - WorkersAIPlaygroundSheetView (Inlined & Cohesive)

struct WorkersAIPlaygroundSheetView: View {
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.themeOnAccent) private var themeOnAccent
    @ObservedObject var viewModel: WorkersAIViewModel
    let model: AIModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: DesignTokens.Spacing.none) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: DesignTokens.Spacing.lg) {
                            if viewModel.chatMessages.isEmpty {
                                // Chat welcome: same shape as NativeEmptyStateView, but the model
                                // name/description are verbatim API text, so it cannot use that
                                // component's LocalizedStringKey title/description.
                                VStack(spacing: DesignTokens.Spacing.lg) {
                                    Image(systemName: ListRowIcon.outline(of: AppSymbol.ai))
                                        .font(DesignTokens.Typography.emptyStateFont)
                                        .foregroundStyle(.secondary)
                                        .padding(.top, DesignTokens.Spacing.section)

                                    Text(model.shortName)
                                        .font(DesignTokens.Typography.headline)

                                    if let desc = model.description {
                                        Text(desc)
                                            .font(DesignTokens.Typography.subheadline)
                                            .foregroundStyle(.secondary)
                                            .multilineTextAlignment(.center)
                                            .padding(.horizontal, DesignTokens.Spacing.xxl)
                                    }
                                }
                            } else {
                                ForEach(viewModel.chatMessages) { msg in
                                    HStack {
                                        if msg.role == "user" {
                                            Spacer(minLength: DesignTokens.Touch.minimum)
                                            Text(verbatim: msg.content)
                                                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                                                .padding(.vertical, DesignTokens.Spacing.lg)
                                                .background(themeAccent)
                                                .foregroundStyle(themeOnAccent)
                                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
                                                .textSelection(.enabled)
                                        } else {
                                            Text(verbatim: msg.content)
                                                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                                                .padding(.vertical, DesignTokens.Spacing.lg)
                                                .background(DesignTokens.Colors.card)
                                                .foregroundStyle(msg.isError ? StatusTone.error.textColor : .primary)
                                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
                                                .textSelection(.enabled)
                                            Spacer(minLength: DesignTokens.Touch.minimum)
                                        }
                                    }
                                    .padding(.horizontal, DesignTokens.Spacing.page)
                                    .id(msg.id)
                                }
                            }
                        }
                        .padding(.vertical, DesignTokens.Spacing.xl)
                    }
                    .onChange(of: viewModel.chatMessages.count) { _ in
                        if let last = viewModel.chatMessages.last {
                            withAnimation(DesignTokens.Motion.easeOutStandard) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }

                Divider()

                HStack(spacing: DesignTokens.Spacing.grid) {
                    TextField("Ask \(model.shortName)…", text: $viewModel.promptInput, axis: .vertical)
                        .lineLimit(1 ... 4)
                        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                        .frame(minHeight: DesignTokens.Touch.minimum)
                        .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                        .submitLabel(.send)
                        .onSubmit {
                            guard !viewModel.isSendingMessage,
                                  !viewModel.promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            else { return }
                            Task { await viewModel.sendMessage(model: model.modelPath) }
                        }

                    Button {
                        Task { await viewModel.sendMessage(model: model.modelPath) }
                    } label: {
                        if viewModel.isSendingMessage {
                            ProgressView()
                                .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                        } else {
                            Image(systemName: AppSymbol.send)
                                .font(DesignTokens.Typography.title3)
                                .foregroundStyle(
                                    viewModel.promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? Color(.tertiaryLabel) : themeAccent
                                )
                                .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                .contentShape(Circle())
                        }
                    }
                    .disabled(viewModel.promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isSendingMessage)
                    .accessibilityLabel(Text("Send"))
                }
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.vertical, DesignTokens.Spacing.md)
                .background(DesignTokens.Colors.page)
            }
            .keyboardDismissible()
            .navigationTitle(model.shortName)
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .onAppear { viewModel.beginPlayground(model: model.modelPath) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        viewModel.clearChat()
                    } label: {
                        Image(systemName: AppSymbol.delete)
                    }
                    .accessibilityLabel("Clear")
                    .disabled(viewModel.chatMessages.isEmpty)
                }
            }
        }
    }
}
