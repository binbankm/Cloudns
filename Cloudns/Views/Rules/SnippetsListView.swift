import SwiftUI

// MARK: - SnippetsListView

struct SnippetsListView: View {
    let zoneId: String
    @StateObject private var viewModel = SnippetsViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @Environment(\.openURL) private var openURL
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
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editingSnippet = nil
                            showingEditorSheet = true
                        } label: {
                            Label("New Snippet Script", systemImage: AppSymbol.code)
                        }
                        .disabled(quota.isFull || isPlanBlocked)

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
                    // Free plan: neither creating nor binding is possible;
                    // the empty state below carries the upgrade action instead.
                    .disabled(isPlanBlocked)
                }
            }
            .sheet(isPresented: $showingEditorSheet) {
                SnippetEditorSheetView(zoneId: zoneId, existingSnippet: editingSnippet, viewModel: viewModel)
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingBindSheet) {
                BindSnippetRuleSheetView(zoneId: zoneId, snippets: viewModel.snippets, viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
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
                    } else {
                        ToastManager.shared.showError("Unknown error")
                        HapticManager.notification(.error)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { rule in
                let ruleName = (rule.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? rule.id
                Text("Are you sure you want to delete trigger rule '\(ruleName)'?")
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
        UnifiedCardPage(onRefresh: {
            await planStore.refresh(zoneId: zoneId)
            guard !isPlanBlocked else { return }
            await viewModel.fetchSnippets(zoneId: zoneId)
        }) {
            if let errorMessage = (viewModel.snippets.isEmpty && viewModel.rules.isEmpty) ? nil : viewModel.errorMessage, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            if viewModel.hasFetchedData && !viewModel.snippets.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if !viewModel.snippets.isEmpty {
                UnifiedCardSection(title: Text("JavaScript Snippets (\(viewModel.snippets.count))")) {
                    UnifiedCardRows(items: viewModel.snippets) { snip in
                        snippetRow(snip)
                    }
                }
            }

            if !viewModel.rules.isEmpty {
                UnifiedCardSection(title: Text("Trigger Rules (\(viewModel.rules.count))")) {
                    UnifiedCardRows(items: viewModel.rules) { rule in
                        ruleRow(rule)
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Snippets…",
            error: (viewModel.snippets.isEmpty && viewModel.rules.isEmpty) ? viewModel.errorMessage : nil,
            isEmpty: (viewModel.hasFetchedData || isPlanBlocked) && viewModel.snippets.isEmpty && viewModel.rules.isEmpty,
            empty: isPlanBlocked
                ? EmptyStateConfig(
                    title: "No Snippets",
                    systemImage: AppSymbol.code,
                    description: "Snippets require the Pro plan or above. This zone is on the Free plan.",
                    actionTitle: "Upgrade on Cloudflare",
                    action: {
                        if let url = CloudflareUpgradeLinks.dashboard {
                            openURL(url)
                        }
                    }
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
            HStack(spacing: DesignTokens.Spacing.md) {
                IconListRow(
                    title: Text(verbatim: snip.snippet_name),
                    subtitle: snippetModifiedText(snip),
                    systemImage: AppIcon.snippets.symbol
                )
                RowChevron()
            }
            .unifiedCardRow()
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
        .accessibilityActions {
            Button("Delete Snippet", role: .destructive) {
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
        RuleRowView(
            rule: rule,
            icon: AppSymbol.routing,
            subtitle: rule.action_parameters?.snippet_name.map { Text("Snippet: \($0)") }
        )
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
        .accessibilityActions {
            Button("Delete Trigger Rule", role: .destructive) {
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: snippetName), String(describing: code)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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

    /// Documented name rule, matching the footer: letters, numbers and underscores.
    private var nameIsValid: Bool {
        let name = snippetName.trimmingCharacters(in: .whitespaces)
        return CustomErrorAssetDraft.isValidName(name)
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                FeatureHintSection(summary: "Cloudflare Snippets is available on Pro, Business, and Enterprise plans.")

                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Snippet Name", text: $snippetName,
                            prompt: "my_snippet", keyboard: .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.next)
                        .disabled(existingSnippet != nil)
                    }
                } footer: {
                    FeatureFooter(text: "Allowed characters: letters, numbers, and underscores.")
                }

                UnifiedCardSection(title: "JavaScript Code (ES Module)") {
                    UnifiedCardGroup {
                        TextEditor(text: $code)
                            .scrollContentBackground(.hidden)
                            .accessibilityLabel(Text("JavaScript Code (ES Module)"))
                            .font(DesignTokens.Typography.footnote.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeightLarge)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .unifiedCardRow()
                    }
                }

                if let errorMessage = errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(existingSnippet?.snippet_name ?? String(localized: "New Snippet"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            let success = await viewModel.saveSnippet(
                                zoneId: zoneId,
                                name: snippetName.trimmingCharacters(in: .whitespaces),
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
                    .disabled(!nameIsValid || code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving || !didLoadExistingCode)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSaving)
            .task {
                if let ex = existingSnippet {
                    snippetName = ex.snippet_name
                    if let fetched = await viewModel.loadSnippetContent(zoneId: zoneId, name: ex.snippet_name) {
                        code = fetched
                        didLoadExistingCode = true
                    } else {
                        errorMessage = viewModel.errorMessage ?? String(localized: "Unknown error")
                    }
                    // Loaded name/code are the baseline, not unsaved changes.
                    initialDraftFingerprint = draftFingerprint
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

    @State private var showingDiscardConfirm = false

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while the form differs from its initial values.
    private var hasUnsavedChanges: Bool { selectedSnippetName != (snippets.first?.snippet_name ?? "") || !ruleDescription.isEmpty || !expression.isEmpty }
    @State private var ruleDescription = ""
    @State private var expression = ""
    @State private var isBinding = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Target Snippet") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Select Snippet", icon: AppSymbol.code,
                            selection: selectedSnippetName,
                            options: snippets.map { FeatureOption(value: $0.snippet_name, verbatim: $0.snippet_name) }
                        ) { selectedSnippetName = $0 }
                            .unifiedCardRow()
                    }
                }

                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Rule Description", text: $ruleDescription,
                        prompt: String(localized: "e.g. Route /api requests to snippet")
                    )
                    .submitLabel(.next)
                }

                UnifiedCardSection(title: Text("Matching Expression"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            TextEditor(text: $expression)
                                .scrollContentBackground(.hidden)
                                .font(DesignTokens.Typography.footnote.monospaced())
                                .frame(minHeight: DesignTokens.Layout.editorMinHeightCompact)
                                .keyboardType(.asciiCapable)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            RegexPlanNotice(expression: expression, zoneId: zoneId)
                        }
                        .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Requests matching this wirefilter expression will execute the selected snippet.")
                })

                if let errorMessage = errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle("Add Trigger Rule")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bind") {
                        Task {
                            isBinding = true
                            errorMessage = nil
                            let success = await viewModel.bindSnippetRule(
                                zoneId: zoneId,
                                snippetName: selectedSnippetName,
                                expression: expression.trimmingCharacters(in: .whitespacesAndNewlines),
                                description: ruleDescription.trimmingCharacters(in: .whitespaces).isEmpty
                                    ? nil : ruleDescription.trimmingCharacters(in: .whitespaces)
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
            .interactiveDismissDisabled(isBinding || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .savingOverlay(isPresented: isBinding)
            .onAppear {
                if selectedSnippetName.isEmpty, let first = snippets.first {
                    selectedSnippetName = first.snippet_name
                }
            }
        }
    }
}
