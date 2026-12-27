import Foundation
import SwiftUI

// MARK: - BulkRedirectListsView

// Apple HIG Compliant Cloudflare Account-Level Bulk Redirect Lists

struct BulkRedirectListsView: View {
    let accountId: String
    @StateObject private var viewModel: BulkRedirectsViewModel
    @State private var showingCreateSheet = false
    @State private var listToDelete: RedirectList?
    @State private var showingDeleteAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: BulkRedirectsViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchLists() }) {
            if !viewModel.lists.isEmpty {
                rulesStatusSection
            }
            if !viewModel.lists.isEmpty {
                UnifiedCardSection(title: "Redirect Lists (\(viewModel.lists.count))") {
                    UnifiedCardRows(items: viewModel.lists) { item in
                        NavigationLink(destination: RedirectListDetailView(accountId: accountId, list: item)) {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                listRow(item)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(item.name, toast: "List Name Copied")
                            } label: {
                                Label("Copy List Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(item.id, toast: "List ID Copied")
                            } label: {
                                Label("Copy List ID", systemImage: AppSymbol.copy)
                            }

                            ruleToggleButton(for: item)

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                listToDelete = item
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete List", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            listToDelete = item
                            showingDeleteAlert = true
                        }
                        .accessibilityAction(named: Text(isRuleActive(item) ?
                                LocalizedStringKey("Disable Redirects") : LocalizedStringKey("Enable Redirects"))) {
                            performRuleToggle(for: item)
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Redirect Lists…",
            isEmpty: viewModel.hasFetchedData && viewModel.lists.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Bulk Redirect Lists",
            emptySystemImage: AppIcon.bulkRedirects.symbol,
            emptyDescription: "Bulk Redirects allow you to define thousands of URL redirects at the account level.",
            emptyActionTitle: "Create List",
            emptyAction: { showingCreateSheet = true },
            errorMessage: viewModel.lists.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchLists() } }
        )
        .keyboardDismissible()
        .navigationTitle("Redirect Lists")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create List")
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateBulkRedirectListSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete List", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: listToDelete) { item in
            Button("Delete '\(item.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteList(id: item.id) }) {
                        ToastManager.shared.showSuccess("Redirect List Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Are you sure you want to delete redirect list '\(item.name)'?")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchLists()
            }
        }
    }

    /// Explains whether lists are actually applied: a list does nothing until a Bulk Redirect rule enables it.
    @ViewBuilder
    private var rulesStatusSection: some View {
        if let error = viewModel.rulesErrorMessage {
            UnifiedCardGroup {
                IconListRow(
                    title: Text("Couldn't load Bulk Redirect rules"),
                    subtitle: Text(verbatim: error),
                    systemImage: AppSymbol.warning,
                    tone: .warning
                )
                .unifiedCardRow()
                UnifiedCardDivider()
                FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                    Task { await viewModel.fetchRules() }
                }
            }
        } else if viewModel.inactiveListCount > 0 {
            UnifiedCardGroup {
                IconListRow(
                    title: Text("\(viewModel.inactiveListCount) lists are not in effect"),
                    subtitle: Text("A redirect list only takes effect after a Bulk Redirect rule enables it. Touch and hold a list to enable it."),
                    systemImage: AppSymbol.warning,
                    tone: .warning
                )
                .unifiedCardRow()
            }
        }
    }

    private func isRuleActive(_ item: RedirectList) -> Bool {
        if case .active = viewModel.status(for: item) { return true }
        return false
    }

    private func performRuleToggle(for item: RedirectList) {
        switch viewModel.status(for: item) {
        case .active:
            Task {
                if await viewModel.disable(item) {
                    HapticManager.notification(.success)
                    ToastManager.shared.showSuccess("Redirect Rule Disabled")
                }
            }
        case .disabled, .notEnabled:
            Task {
                if await viewModel.enable(item) {
                    HapticManager.notification(.success)
                    ToastManager.shared.showSuccess("Redirect Rule Enabled")
                }
            }
        case .none:
            break
        }
    }

    @ViewBuilder
    private func ruleToggleButton(for item: RedirectList) -> some View {
        switch viewModel.status(for: item) {
        case .active:
            Button {
                Task {
                    if await viewModel.disable(item) {
                        HapticManager.notification(.success)
                        ToastManager.shared.showSuccess("Redirect Rule Disabled")
                    }
                }
            } label: {
                Label("Disable Redirects", systemImage: AppSymbol.pause)
            }
            .tint(StatusTone.inactive.color)
        case .disabled, .notEnabled:
            Button {
                Task {
                    if await viewModel.enable(item) {
                        HapticManager.notification(.success)
                        ToastManager.shared.showSuccess("Redirect Rule Enabled")
                    }
                }
            } label: {
                Label("Enable Redirects", systemImage: AppSymbol.resume)
            }
            .tint(StatusTone.success.color)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func statusBadge(for item: RedirectList) -> some View {
        if viewModel.busyListNames.contains(item.name) {
            ProgressView()
                .controlSize(.small)
        } else {
            switch viewModel.status(for: item) {
            case .active:
                Text("Active").capsuleBadge(.success)
            case .disabled:
                Text("Rule Disabled").capsuleBadge(.neutral)
            case .notEnabled:
                Text("Not Enabled").capsuleBadge(.warning)
            case .none:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func listRow(_ item: RedirectList) -> some View {
        IconListRow(
            title: Text(verbatim: item.name),
            subtitle: listSubtitle(item),
            systemImage: AppIcon.bulkRedirects.symbol
        ) {
            statusBadge(for: item)
        }
    }

    private func listSubtitle(_ item: RedirectList) -> Text? {
        var parts: [Text] = []
        if let desc = item.description, !desc.isEmpty {
            parts.append(Text(verbatim: desc))
        }
        if let count = item.count {
            parts.append(Text("\(count) items"))
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { $0 + Text(verbatim: " · ") + $1 }
    }
}

// MARK: - CreateBulkRedirectListSheetView (Inlined & Cohesive)

struct CreateBulkRedirectListSheetView: View {
    @ObservedObject var viewModel: BulkRedirectsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: name), String(describing: description)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var description = ""
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isDuplicate: Bool {
        viewModel.lists.contains { $0.name == trimmedName }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "List Name", text: $name,
                            prompt: "legacy_domains", keyboard: .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.next)
                        UnifiedCardDivider()
                        DeveloperStackedFormField(title: "Description (Optional)", text: $description)
                            .submitLabel(.done)
                    }
                } footer: {
                    if isDuplicate {
                        Text("A redirect list with this name already exists.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Redirect List")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            let success = await viewModel.createList(
                                name: trimmedName,
                                description: description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? nil : description.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Redirect List Created")
                                dismiss()
                            } else {
                                // Surface the failure in the sheet instead of
                                // leaving the user with only a haptic.
                                errorMessage = viewModel.errorMessage
                                    ?? String(localized: "Failed to Create Redirect List")
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(trimmedName.isEmpty || isDuplicate || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }
}
