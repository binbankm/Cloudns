import SwiftUI

// MARK: - KVNamespaceKeysView

struct KVNamespaceKeysView: View {
    let accountId: String
    let namespace: KVNamespace

    @StateObject private var viewModel: KVViewModel
    @State private var showingAddKeySheet = false
    @State private var keyToDelete: String?
    @State private var showingDeleteAlert = false
    @State private var searchText = ""
    @State private var loadedOnce = false

    init(accountId: String, namespace: KVNamespace) {
        self.accountId = accountId
        self.namespace = namespace
        _viewModel = StateObject(wrappedValue: KVViewModel(accountId: accountId))
    }

    private var filteredKeys: [KVKey] {
        if searchText.isEmpty { return viewModel.keys }
        return viewModel.keys.filter { $0.name.localizedStandardContains(searchText) }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchKeys(for: namespace.id) }) {
            if !filteredKeys.isEmpty {
                UnifiedCardSection(title: "Keys (\(filteredKeys.count))") {
                    UnifiedCardRows(items: filteredKeys) { k in keyRow(k) }
                }
            }
        }
        .listState(
            isLoading: !loadedOnce && viewModel.isLoading,
            loadingMessage: "Loading…",
            isEmpty: loadedOnce && !viewModel.isLoading && viewModel.keys.isEmpty,
            emptyTitle: "No Keys",
            emptySystemImage: AppSymbol.key,
            emptyDescription: "This namespace has no keys yet.",
            emptyActionTitle: "Add Key",
            emptyAction: { showingAddKeySheet = true },
            isSearchEmpty: loadedOnce && !viewModel.keys.isEmpty && filteredKeys.isEmpty && !searchText.isEmpty,
            searchQuery: searchText,
            errorMessage: (loadedOnce && viewModel.keys.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchKeys(for: namespace.id) } }
        )
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search Keys"
        )
        .navigationTitle(namespace.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddKeySheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Key")
            }
        }
        .sheet(isPresented: $showingAddKeySheet) {
            KVAddKeySheetView(
                viewModel: viewModel, namespaceId: namespace.id,
                existingKeys: Set(viewModel.keys.map(\.name))
            )
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Key", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: keyToDelete) { key in
            Button("Delete '\(key)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteKey(namespaceId: namespace.id, key: key)
                        ToastManager.shared.showSuccess("Key Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Key")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { key in
            Text("Are you sure you want to delete key '\(key)' from namespace '\(namespace.title)'?")
        }
        .task {
            await viewModel.fetchKeys(for: namespace.id)
            loadedOnce = true
        }
    }

    @ViewBuilder
    private func keyRow(_ k: KVKey) -> some View {
        NavigationLink {
            KVKeyValueDetailView(viewModel: viewModel, namespaceId: namespace.id, keyName: k.name, expiration: k.expiration)
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                IconListRow(
                    title: Text(verbatim: k.name),
                    subtitle: expirationText(k),
                    systemImage: AppSymbol.key
                )
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                copyToClipboard(k.name, toast: "Key Name Copied")
            } label: {
                Label("Copy Key Name", systemImage: AppSymbol.copy)
            }

            Divider()

            Button(role: .destructive) {
                HapticManager.impact(.medium)
                keyToDelete = k.name
                showingDeleteAlert = true
            } label: {
                Label("Delete Key", systemImage: AppSymbol.delete)
            }
        }
        .accessibilityAction(named: Text("Delete")) {
            HapticManager.impact(.medium)
            keyToDelete = k.name
            showingDeleteAlert = true
        }
    }

    private func expirationText(_ key: KVKey) -> Text? {
        guard let exp = key.expiration else { return nil }
        let date = Date(timeIntervalSince1970: Double(exp))
        return Text("Expires \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - KVKeyValueDetailView

struct KVKeyValueDetailView: View {
    @ObservedObject var viewModel: KVViewModel
    let namespaceId: String
    let keyName: String
    var expiration: Int?
    @State private var showingEditSheet = false

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchValue(namespaceId: namespaceId, key: keyName) }) {
            // The navigation title already names the key; one labeled,
            // copyable row keeps the full name reachable without a header
            // card repeating it.
            UnifiedCardGroup {
                DeveloperStackedValueRow(
                    title: "Key Name", value: keyName, copyToast: "Key Name Copied"
                )
            }

            if let expiration {
                UnifiedCardGroup {
                    LabeledValueRow(
                        title: "Expires",
                        value: Date(timeIntervalSince1970: Double(expiration))
                            .displayFormatted(date: .abbreviated, time: .shortened)
                    )
                }
            }

            UnifiedCardSection(title: "Value") {
                UnifiedCardGroup {
                    if viewModel.isValueLoading {
                        ToolLoadingRow(message: "Loading…")
                    } else if let err = viewModel.valueError {
                        PlanAwareErrorSection.Row(message: err)
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await viewModel.fetchValue(namespaceId: namespaceId, key: keyName) }
                        }
                    } else if let val = viewModel.selectedKeyValue {
                        if val.isEmpty {
                            InlineEmptyRow("This key has an empty value.")
                                .unifiedCardRow()
                        } else {
                            ToolCopyValueRow(value: val, toast: "Value Copied")
                                .unifiedCardRow()
                        }
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Edit", icon: AppSymbol.edit, trailing: { RowChevron() }) {
                            showingEditSheet = true
                        }
                    } else {
                        InlineEmptyRow("No value retrieved")
                            .unifiedCardRow()
                    }
                }
            }
        }
        .navigationTitle(keyName)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEditSheet, onDismiss: {
            Task { await viewModel.fetchValue(namespaceId: namespaceId, key: keyName) }
        }) {
            KVAddKeySheetView(
                viewModel: viewModel, namespaceId: namespaceId,
                initialKey: keyName, initialValue: viewModel.selectedKeyValue ?? "",
                expiration: expiration
            )
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .task {
            await viewModel.fetchValue(namespaceId: namespaceId, key: keyName)
        }
    }
}

// MARK: - KVAddKeySheetView

struct KVAddKeySheetView: View {
    @ObservedObject var viewModel: KVViewModel
    let namespaceId: String
    @Environment(\.dismiss) private var dismiss

    @State private var key: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: key), String(describing: value)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var value: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    private let isEditing: Bool
    private let expiration: Int?
    var existingKeys: Set<String> = []

    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isDuplicateKey: Bool { !isEditing && existingKeys.contains(trimmedKey) }

    init(
        viewModel: KVViewModel, namespaceId: String,
        initialKey: String? = nil, initialValue: String = "", expiration: Int? = nil,
        existingKeys: Set<String> = []
    ) {
        self.viewModel = viewModel
        self.namespaceId = namespaceId
        _key = State(initialValue: initialKey ?? "")
        _value = State(initialValue: initialValue)
        isEditing = initialKey != nil
        self.expiration = expiration
        self.existingKeys = existingKeys
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Key Name", text: $key, prompt: "user_1001", isTechnical: true)
                            .disabled(isEditing)
                    }
                } footer: {
                    if isDuplicateKey {
                        Text("This key already exists. Saving will replace its value.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    }
                }

                UnifiedCardSection(title: "Value") {
                    UnifiedCardGroup {
                        TextEditor(text: $value)
                            .scrollContentBackground(.hidden)
                            .font(DesignTokens.Typography.callout.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .accessibilityLabel(Text("Value"))
                            .padding(DesignTokens.Spacing.cardPadding)
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(isEditing ? "Edit KV Key" : "Add KV Key")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            do {
                                // Re-apply the remaining TTL: a PUT without
                                // expiration_ttl would clear the expiration.
                                let remainingTTL = expiration.map {
                                    max(60, $0 - Int(Date().timeIntervalSince1970))
                                }
                                try await viewModel.saveKey(
                                    namespaceId: namespaceId,
                                    key: trimmedKey,
                                    value: value,
                                    ttl: remainingTTL,
                                    isNew: !isEditing
                                )
                                ToastManager.shared.showSuccess("Key Saved")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(trimmedKey.isEmpty || isSaving)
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
        }
    }
}
