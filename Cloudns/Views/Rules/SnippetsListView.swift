import SwiftUI

// MARK: - SnippetsListView

// Apple HIG Compliant Cloudflare Edge JavaScript Snippets & Phase Rules

struct SnippetsListView: View {
    let zoneId: String
    @StateObject private var viewModel = SnippetsViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingEditorSheet = false
    @State private var showingBindSheet = false
    @State private var editingSnippet: SnippetItem?
    @State private var snippetToDelete: SnippetItem?
    @State private var ruleToDelete: WAFRule?
    @State private var showingDeleteSnippetAlert = false
    @State private var showingDeleteRuleAlert = false

    /// Snippets: Free 0, Pro 25, Business 50, Enterprise 300 (see CloudflareFeatureCatalog).
    private var quota: QuotaUsage {
        QuotaUsage(used: viewModel.snippets.count, limit: CloudflareFeatureCatalog.quota(.snippets, tier: planStore.tier(for: zoneId)))
    }

    private var isPlanBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.snippets, tier: planStore.tier(for: zoneId))
    }

    var body: some View {
        contentView
            .navigationTitle("Edge Snippets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            editingSnippet = nil
                            showingEditorSheet = true
                        } label: {
                            Label("New Snippet Script", systemImage: AppSymbol.code)
                        }
                        .disabled(quota.isFull)

                        Button {
                            showingBindSheet = true
                        } label: {
                            Label("Add Trigger Rule", systemImage: AppSymbol.routing)
                        }
                        .disabled(viewModel.snippets.isEmpty)
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Add Snippet or Trigger Rule")
                }
            }
            .sheet(isPresented: $showingEditorSheet) {
                SnippetEditorSheetView(zoneId: zoneId, existingSnippet: editingSnippet, viewModel: viewModel)
            }
            .sheet(isPresented: $showingBindSheet) {
                BindSnippetRuleSheetView(zoneId: zoneId, snippets: viewModel.snippets, viewModel: viewModel)
            }
            .confirmationDialog("Delete Snippet", isPresented: $showingDeleteSnippetAlert, titleVisibility: .visible, presenting: snippetToDelete) { snip in
                Button("Delete '\(snip.snippet_name)'", role: .destructive) {
                    Task {
                        if await viewModel.deleteSnippet(zoneId: zoneId, snippetName: snip.snippet_name) {
                            ToastManager.shared.showSuccess("Snippet Deleted")
                            HapticManager.notification(.success)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { snip in
                Text("Are you sure you want to delete snippet '\(snip.snippet_name)'?")
            }
            .confirmationDialog("Delete Trigger Rule", isPresented: $showingDeleteRuleAlert, titleVisibility: .visible, presenting: ruleToDelete) { rule in
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Rule")
                Button("Delete '\(ruleName)'", role: .destructive) {
                    if let rId = viewModel.rulesetId {
                        Task {
                            if await viewModel.deleteSnippetRule(zoneId: zoneId, rulesetId: rId, ruleId: rule.id) {
                                ToastManager.shared.showSuccess("Trigger Rule Deleted")
                                HapticManager.notification(.success)
                            }
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { rule in
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? rule.id
                Text("Are you sure you want to delete trigger rule '\(ruleName)'?")
            }
            .refreshable {
                await planStore.refresh(zoneId: zoneId)
                guard !isPlanBlocked else { return }
                await viewModel.fetchSnippets(zoneId: zoneId)
            }
            .task {
                await planStore.ensureLoaded(zoneId: zoneId)
                // Free has no snippets (quota 0): don't call an API the plan can't use.
                if !viewModel.hasFetchedData && !isPlanBlocked {
                    await viewModel.fetchSnippets(zoneId: zoneId)
                }
            }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.snippets.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.snippets.isEmpty {
                Section("JavaScript Snippets (\(viewModel.snippets.count))") {
                    ForEach(viewModel.snippets) { snip in
                        snippetRow(snip)
                    }
                }
            }

            if !viewModel.rules.isEmpty {
                Section("Trigger Rules (\(viewModel.rules.count))") {
                    ForEach(viewModel.rules) { rule in
                        ruleRow(rule)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Snippets…",
            error: (viewModel.snippets.isEmpty && viewModel.rules.isEmpty) ? viewModel.errorMessage : nil,
            isEmpty: (viewModel.hasFetchedData || isPlanBlocked) && viewModel.snippets.isEmpty && viewModel.rules.isEmpty,
            empty: isPlanBlocked
                ? EmptyStateConfig(
                    title: "No Snippets",
                    systemImage: AppSymbol.code,
                    description: "Snippets require the Pro plan or above. This zone is on the Free plan."
                )
                : EmptyStateConfig(
                    title: "No Snippets",
                    systemImage: AppSymbol.code,
                    description: "Run lightweight JavaScript logic on incoming requests directly at the Cloudflare edge.",
                    actionTitle: "Create Snippet",
                    action: {
                        editingSnippet = nil
                        showingEditorSheet = true
                    }
                ),
            onRetry: {
                Task { await viewModel.fetchSnippets(zoneId: zoneId) }
            }
        )
    }

    @ViewBuilder
    private func snippetRow(_ snip: SnippetItem) -> some View {
        Button {
            HapticManager.selection()
            editingSnippet = snip
            showingEditorSheet = true
        } label: {
            HStack(spacing: 8) {
                IconListRow(
                    title: Text(verbatim: snip.snippet_name),
                    subtitle: snippetModifiedText(snip),
                    systemImage: AppIcon.snippets.symbol
                )
                RowChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                copyToClipboard(snip.snippet_name, toast: "Snippet Name Copied")
            } label: {
                Label("Copy Snippet Name", systemImage: AppSymbol.copy)
            }

            Divider()

            Button(role: .destructive) {
                HapticManager.impact(.medium)
                snippetToDelete = snip
                showingDeleteSnippetAlert = true
            } label: {
                Label("Delete Snippet", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            ConfirmDeleteSwipeButton {
                HapticManager.impact(.medium)
                snippetToDelete = snip
                showingDeleteSnippetAlert = true
            }
        }
    }

    private func snippetModifiedText(_ snip: SnippetItem) -> Text? {
        guard let modified = snip.modifiedOn, let date = DateFormatters.parseISO8601(modified) else { return nil }
        return Text("Modified: \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }

    private func triggerRuleTitle(_ rule: WAFRule) -> Text {
        if let desc = rule.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Text(verbatim: desc)
        }
        return Text("Snippet Trigger Rule")
    }

    @ViewBuilder
    private func ruleRow(_ rule: WAFRule) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            IconListRow(
                title: triggerRuleTitle(rule),
                subtitle: rule.action_parameters?.snippet_name.map { Text("Snippet: \($0)") },
                systemImage: AppSymbol.routing,
                isActive: rule.enabled
            ) {
                Text(rule.enabled ? LocalizedStringKey("Active") : LocalizedStringKey("Disabled"))
                    .capsuleBadge(rule.enabled ? .success : .neutral)
            }

            RuleExpressionText(expression: rule.expression)
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .contextMenu {
            if let desc = rule.description {
                Button {
                    copyToClipboard(desc, toast: "Rule Description Copied")
                } label: {
                    Label("Copy Description", systemImage: AppSymbol.copy)
                }
            }

            Button {
                copyToClipboard(rule.expression, toast: "Expression Copied")
            } label: {
                Label("Copy Expression", systemImage: AppSymbol.copy)
            }

            Divider()

            Button(role: .destructive) {
                HapticManager.impact(.medium)
                ruleToDelete = rule
                showingDeleteRuleAlert = true
            } label: {
                Label("Delete Trigger Rule", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            ConfirmDeleteSwipeButton {
                HapticManager.impact(.medium)
                ruleToDelete = rule
                showingDeleteRuleAlert = true
            }
        }
    }
}

// MARK: - SnippetEditorSheetView (Inlined & Cohesive)

struct SnippetEditorSheetView: View {
    let zoneId: String
    let existingSnippet: SnippetItem?
    @ObservedObject var viewModel: SnippetsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var snippetName = ""
    @State private var code = """
    export default {
      async fetch(request) {
        // Modify request or response on the edge
        return fetch(request);
      }
    };
    """
    @State private var isSaving = false
    @State private var errorMessage: String?
    /// Existing code must load before Save is allowed, or the template would overwrite it.
    @State private var didLoadExistingCode: Bool

    init(zoneId: String, existingSnippet: SnippetItem?, viewModel: SnippetsViewModel) {
        self.zoneId = zoneId
        self.existingSnippet = existingSnippet
        self.viewModel = viewModel
        _didLoadExistingCode = State(initialValue: existingSnippet == nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                FeatureHintSection(summary: "Cloudflare Snippets is available on Pro, Business, and Enterprise plans.")

                Section(footer: FeatureFooter(text: "Allowed characters: letters, numbers, and underscores.")) {
                    LabeledFormField(
                        title: "Snippet Name", text: $snippetName,
                        prompt: "my_snippet", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)
                    .disabled(existingSnippet != nil)
                }

                Section("JavaScript Code (ES Module)") {
                    TextEditor(text: $code)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 180)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(existingSnippet?.snippet_name ?? String(localized: "New Snippet"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            let success = await viewModel.saveSnippet(
                                zoneId: zoneId,
                                name: snippetName,
                                code: code
                            )
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Snippet Saved")
                                dismiss()
                            } else {
                                errorMessage = viewModel.errorMessage
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(snippetName.trimmingCharacters(in: .whitespaces).isEmpty || code.isEmpty || isSaving || !didLoadExistingCode)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
            .task {
                if let ex = existingSnippet {
                    snippetName = ex.snippet_name
                    if let fetched = await viewModel.loadSnippetContent(zoneId: zoneId, name: ex.snippet_name) {
                        code = fetched
                        didLoadExistingCode = true
                    } else {
                        errorMessage = String(localized: "Unknown error")
                    }
                }
            }
        }
    }
}

// MARK: - BindSnippetRuleSheetView (Inlined & Cohesive)

struct BindSnippetRuleSheetView: View {
    let zoneId: String
    let snippets: [SnippetItem]
    @ObservedObject var viewModel: SnippetsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSnippetName = ""
    @State private var ruleDescription = ""
    @State private var expression = "http.request.uri.path starts_with \"/api\""
    @State private var isBinding = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Target Snippet") {
                    Picker("Select Snippet", selection: $selectedSnippetName) {
                        ForEach(snippets) { snip in
                            Text(verbatim: snip.snippet_name).tag(snip.snippet_name)
                        }
                    }
                    .selectableMenuValue()
                }

                Section {
                    LabeledFormField(
                        title: "Rule Description", text: $ruleDescription,
                        prompt: String(localized: "e.g. Route /api requests to snippet")
                    )
                    .submitLabel(.next)
                }

                Section {
                    TextEditor(text: $expression)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    RegexPlanNotice(expression: expression, zoneId: zoneId)
                } header: {
                    Text("Matching Expression")
                } footer: {
                    FeatureFooter(text: "Requests matching this wirefilter expression will execute the selected snippet.")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Add Trigger Rule")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bind") {
                        Task {
                            isBinding = true
                            errorMessage = nil
                            let success = await viewModel.bindSnippetRule(
                                zoneId: zoneId,
                                snippetName: selectedSnippetName,
                                expression: expression,
                                description: ruleDescription.isEmpty ? nil : ruleDescription
                            )
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Trigger Rule Created")
                                dismiss()
                            } else {
                                errorMessage = viewModel.errorMessage
                                HapticManager.notification(.error)
                            }
                            isBinding = false
                        }
                    }
                    .disabled(selectedSnippetName.isEmpty || expression.trimmingCharacters(in: .whitespaces).isEmpty || isBinding)
                }
            }
            .interactiveDismissDisabled(isBinding)
            .savingOverlay(isPresented: isBinding)
            .onAppear {
                if selectedSnippetName.isEmpty, let first = snippets.first {
                    selectedSnippetName = first.snippet_name
                }
            }
        }
    }
}
