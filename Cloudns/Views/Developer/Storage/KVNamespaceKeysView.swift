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
        List {
            if !filteredKeys.isEmpty {
                Section("Keys (\(filteredKeys.count))") {
                    ForEach(filteredKeys) { k in
                        NavigationLink {
                            KVKeyValueDetailView(viewModel: viewModel, namespaceId: namespace.id, keyName: k.name)
                        } label: {
                            IconListRow(
                                title: Text(verbatim: k.name),
                                subtitle: expirationText(k),
                                systemImage: AppSymbol.key
                            )
                        }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                keyToDelete = k.name
                                showingDeleteAlert = true
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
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
        .searchable(text: $searchText, prompt: "Search Keys")
        .navigationTitle(namespace.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddKeySheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel(Text("Add"))
            }
        }
        .sheet(isPresented: $showingAddKeySheet) {
            KVAddKeySheetView(viewModel: viewModel, namespaceId: namespace.id)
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
        .refreshable {
            await viewModel.fetchKeys(for: namespace.id)
        }
        .task {
            await viewModel.fetchKeys(for: namespace.id)
            loadedOnce = true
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
    @State private var showingEditSheet = false

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.key,
                    title: keyName,
                    copyValues: [HeaderCopyValue(value: keyName, copiedToast: "Key Name Copied")]
                )
                .cardListRow()
            }

            Section("Value") {
                if viewModel.isValueLoading {
                    ToolLoadingRow(message: "Loading…")
                } else if let err = viewModel.valueError {
                    HStack(spacing: 8) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                            .accessibilityHidden(true)
                        ErrorMessageText(err, font: .caption, alignment: .leading)
                    }
                    FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                        Task { await viewModel.fetchValue(namespaceId: namespaceId, key: keyName) }
                    }
                } else if let val = viewModel.selectedKeyValue {
                    ToolCopyValueRow(value: val, toast: "Value Copied")
                    FeatureButtonRow(title: "Edit", icon: AppSymbol.edit, trailing: { RowChevron() }) {
                        showingEditSheet = true
                    }
                } else {
                    InlineEmptyRow("No value retrieved")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(keyName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.fetchValue(namespaceId: namespaceId, key: keyName)
        }
        .sheet(isPresented: $showingEditSheet, onDismiss: {
            Task { await viewModel.fetchValue(namespaceId: namespaceId, key: keyName) }
        }) {
            KVAddKeySheetView(
                viewModel: viewModel, namespaceId: namespaceId,
                initialKey: keyName, initialValue: viewModel.selectedKeyValue ?? ""
            )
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
    @State private var value: String
    @State private var isSaving = false
    @State private var errorMessage: String?
    private let isEditing: Bool

    init(viewModel: KVViewModel, namespaceId: String, initialKey: String? = nil, initialValue: String = "") {
        self.viewModel = viewModel
        self.namespaceId = namespaceId
        _key = State(initialValue: initialKey ?? "")
        _value = State(initialValue: initialValue)
        isEditing = initialKey != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Key Name", text: $key, prompt: "user_1001", isTechnical: true)
                        .disabled(isEditing)
                }

                Section("Value") {
                    TextEditor(text: $value)
                        .font(.caption.monospaced())
                        .frame(minHeight: 120)
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEditing ? "Edit KV Key" : "Add KV Key")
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
                            do {
                                try await viewModel.saveKey(namespaceId: namespaceId, key: key.trimmingCharacters(in: .whitespaces), value: value)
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
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
