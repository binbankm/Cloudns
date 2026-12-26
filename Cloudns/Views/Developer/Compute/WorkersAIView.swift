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
        List {
            FeatureHintSection(summary: "Serverless LLM & vision model inference")
            if !viewModel.filteredModels.isEmpty {
                ForEach(viewModel.groupedModels.keys.sorted(), id: \.self) { taskName in
                    if let list = viewModel.groupedModels[taskName], !list.isEmpty {
                        Section {
                            ForEach(list) { model in
                                Button {
                                    HapticManager.selection()
                                    selectedModelForPlayground = model
                                } label: {
                                    modelRow(model)
                                }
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
                            }
                        } header: {
                            categoryHeader(taskName, count: list.count)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search AI Models"
        )
        .navigationTitle("Workers AI")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedModelForPlayground) { model in
            WorkersAIPlaygroundSheetView(viewModel: viewModel, model: model)
        }
        .refreshable {
            await viewModel.fetchModels()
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
        HStack(spacing: 6) {
            Image(systemName: ListRowIcon.outline(of: iconForTask(rawName)))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            Text(localizedTaskName(rawName))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)

            Spacer()

            Text("\(count)")
                .monospacedDigit()
                .capsuleBadge(.neutral)
        }
    }

    @ViewBuilder
    private func modelRow(_ model: AIModel) -> some View {
        HStack(spacing: 8) {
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
            RowChevron()
        }
    }

    private func modelDescription(_ model: AIModel) -> Text? {
        guard let desc = model.description, !desc.isEmpty else { return nil }
        return Text(verbatim: desc)
    }

    private func vendorFromModel(_ model: AIModel) -> String? {
        let parts = model.modelPath.split(separator: "/")
        if parts.count >= 2 {
            let v = String(parts[parts.count - 2])
            if v != "@cf" {
                return v.capitalized
            }
        }
        return nil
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
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if viewModel.chatMessages.isEmpty {
                            // Chat welcome: same shape as NativeEmptyStateView, but the model
                            // name/description are verbatim API text, so it cannot use that
                            // component's LocalizedStringKey title/description.
                            VStack(spacing: 12) {
                                Image(systemName: ListRowIcon.outline(of: AppSymbol.ai))
                                    .font(IconStyle.emptyStateFont)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 24)

                                Text(model.shortName)
                                    .font(.headline)

                                if let desc = model.description {
                                    Text(desc)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 20)
                                }
                            }
                        } else {
                            ForEach(viewModel.chatMessages) { msg in
                                HStack {
                                    if msg.role == "user" {
                                        Spacer(minLength: 48)
                                        Text(verbatim: msg.content)
                                            .padding(.horizontal, LayoutSpacing.cardPadding)
                                            .padding(.vertical, 10)
                                            .background(themeAccent)
                                            .foregroundStyle(themeOnAccent)
                                            .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
                                            .textSelection(.enabled)
                                    } else {
                                        Text(verbatim: msg.content)
                                            .padding(.horizontal, LayoutSpacing.cardPadding)
                                            .padding(.vertical, 10)
                                            .background(Color(uiColor: .secondarySystemGroupedBackground))
                                            .foregroundStyle(msg.isError ? StatusTone.error.textColor : .primary)
                                            .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
                                            .textSelection(.enabled)
                                        Spacer(minLength: 48)
                                    }
                                }
                                .padding(.horizontal, LayoutSpacing.page)
                            }
                        }
                    }
                    .padding(.vertical, 16)
                }

                Divider()

                HStack(spacing: LayoutSpacing.grid) {
                    TextField("Ask \(model.shortName)…", text: $viewModel.promptInput)
                        .padding(.horizontal, LayoutSpacing.cardPadding)
                        .frame(minHeight: LayoutSpacing.minTapTarget)
                        .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
                        .submitLabel(.send)
                        .onSubmit {
                            Task { await viewModel.sendMessage(model: model.modelPath) }
                        }

                    Button {
                        Task { await viewModel.sendMessage(model: model.modelPath) }
                    } label: {
                        if viewModel.isSendingMessage {
                            ProgressView()
                                .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                        } else {
                            Image(systemName: AppSymbol.send)
                                .font(.title3)
                                .foregroundStyle(
                                    viewModel.promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        ? Color(.tertiaryLabel) : themeAccent
                                )
                                .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                                .contentShape(Circle())
                        }
                    }
                    .disabled(viewModel.promptInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isSendingMessage)
                    .accessibilityLabel(Text("Send"))
                }
                .padding(.horizontal, LayoutSpacing.page)
                .padding(.vertical, 8)
                .background(Color(uiColor: .systemGroupedBackground))
            }
            .keyboardDismissible()
            .navigationTitle(model.shortName)
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .onAppear { viewModel.beginPlayground(model: model.modelPath) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(themeAccent)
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
