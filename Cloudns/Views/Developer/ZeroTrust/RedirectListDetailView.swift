import SwiftUI

// MARK: - RedirectListDetailView

// Apple HIG Compliant Cloudflare Bulk Redirect List Inspector & URL Item Mapper

struct RedirectListDetailView: View {
    let accountId: String
    let list: RedirectList
    @State private var items: [RedirectListItem] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var showingAddSheet = false
    @State private var itemToDelete: RedirectListItem?
    @State private var showingDeleteConfirm = false
    @State private var loadError: String?
    @State private var hasLoaded = false

    private var filteredItems: [RedirectListItem] {
        if searchText.isEmpty { return items }
        let query = searchText.lowercased()
        return items.filter { item in
            item.redirect.sourceUrl.lowercased().contains(query) ||
                item.redirect.targetUrl.lowercased().contains(query)
        }
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.redirect,
                    title: list.name,
                    subtitle: list.description.flatMap { $0.isEmpty ? nil : $0 }
                )
                .cardListRow()
            }

            Section("List Metadata") {
                LabeledValueRow(title: "List ID", value: list.id, isTechnical: true)
            }

            // Inline states: full-screen empty/error covered the header and metadata.
            if hasLoaded && !isLoading && items.isEmpty {
                Section {
                    if let loadError {
                        PlanAwareErrorSection.Row(message: loadError)
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await fetchItems() }
                        }
                    } else {
                        InlineEmptyRow("Add URL redirect rules to this list.")
                        FeatureButtonRow(title: "Add Redirect Item", icon: AppSymbol.add, trailing: { RowChevron() }) {
                            showingAddSheet = true
                        }
                    }
                } header: {
                    if loadError == nil {
                        Text("No Redirect Items")
                    } else {
                        Text("Redirect Items (\(items.count))")
                    }
                }
            }

            if !filteredItems.isEmpty {
                Section("Redirect Items (\(filteredItems.count))") {
                    ForEach(filteredItems) { item in
                        redirectItemRow(item)
                            .contextMenu {
                                Button {
                                    copyToClipboard(item.redirect.sourceUrl, toast: "Source URL Copied")
                                } label: {
                                    Label("Copy Source URL", systemImage: AppSymbol.copy)
                                }

                                Button {
                                    copyToClipboard(item.redirect.targetUrl, toast: "Target URL Copied")
                                } label: {
                                    Label("Copy Target URL", systemImage: AppSymbol.copy)
                                }

                                Divider()

                                Button(role: .destructive) {
                                    HapticManager.impact(.medium)
                                    itemToDelete = item
                                    showingDeleteConfirm = true
                                } label: {
                                    Label("Delete Redirect Item", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    itemToDelete = item
                                    showingDeleteConfirm = true
                                    HapticManager.impact(.medium)
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: isLoading && items.isEmpty,
            loadingMessage: "Loading Redirect Items…",
            isSearchEmpty: !isLoading && !items.isEmpty && filteredItems.isEmpty && !searchText.isEmpty,
            searchQuery: searchText
        )
        .keyboardDismissible()
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Redirect Items"
        )
        .navigationTitle(list.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await fetchItems()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Redirect Item")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddRedirectItemSheetView(accountId: accountId, listId: list.id) {
                Task { await fetchItems() }
            }
        }
        .confirmationDialog("Delete Redirect Item", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            if let item = itemToDelete {
                Button("Delete '\(item.redirect.sourceUrl)'", role: .destructive) {
                    Task {
                        if await deleteItem(id: item.id) {
                            ToastManager.shared.showSuccess("Redirect Item Deleted")
                        }
                        itemToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                itemToDelete = nil
            }
        } message: {
            Text("Are you sure you want to delete this redirect rule?")
        }
        .task {
            await fetchItems()
        }
    }

    private func fetchItems() async {
        isLoading = true
        do {
            self.items = try await BulkRedirectService.shared.listRedirectListItems(accountId: accountId, listId: list.id)
            loadError = nil
        } catch {
            // Keep known items; a failed fetch is not an empty list.
            loadError = error.localizedDescription
        }
        hasLoaded = true
        isLoading = false
    }

    private func deleteItem(id: String) async -> Bool {
        do {
            _ = try await BulkRedirectService.shared.deleteRedirectListItems(accountId: accountId, listId: list.id, itemIds: [id])
            HapticManager.notification(.success)
            await fetchItems()
            return true
        } catch {
            HapticManager.notification(.error)
            ToastManager.shared.showError(raw: error.localizedDescription)
            return false
        }
    }

    @ViewBuilder
    private func redirectItemRow(_ item: RedirectListItem) -> some View {
        IconListRow(
            title: Text(verbatim: item.redirect.sourceUrl),
            subtitle: Text(verbatim: item.redirect.targetUrl),
            systemImage: AppSymbol.redirect
        ) {
            if let statusCode = item.redirect.statusCode {
                Text(verbatim: "\(statusCode)").capsuleBadge(.neutral)
            } else {
                Text("Unknown").capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - AddRedirectItemSheetView (Inlined & Cohesive)

struct AddRedirectItemSheetView: View {
    let accountId: String
    let listId: String
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var sourceUrl = ""
    @State private var targetUrl = ""
    @State private var statusCode = 301
    @State private var preserveQueryString = false
    @State private var subpathMatching = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Source URL", text: $sourceUrl,
                        prompt: "example.com/old", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)

                    LabeledFormField(
                        title: "Target URL", text: $targetUrl,
                        prompt: "https://example.com/new", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                }

                Section("Redirect Behavior") {
                    Picker(selection: $statusCode) {
                        Text("301 (Permanent)").tag(301)
                        Text("302 (Temporary)").tag(302)
                        Text("307 (Temporary Redirect)").tag(307)
                        Text("308 (Permanent Redirect)").tag(308)
                    } label: {
                        FeatureRowLabel(title: "Status Code", icon: AppSymbol.redirect)
                    }
                    .selectableMenuValue()

                    FeatureToggleRow(
                        title: "Preserve Query String", icon: AppSymbol.link,
                        settingId: nil, isOn: preserveQueryString
                    ) {
                        preserveQueryString = $0
                    }
                    FeatureToggleRow(
                        title: "Enable Subpath Matching", icon: AppSymbol.forwardCircle,
                        settingId: nil, isOn: subpathMatching
                    ) {
                        subpathMatching = $0
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Add Redirect Item")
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
                            let item = RedirectItemDetail(
                                sourceUrl: sourceUrl.trimmingCharacters(in: .whitespaces),
                                targetUrl: targetUrl.trimmingCharacters(in: .whitespaces),
                                statusCode: statusCode,
                                preserveQueryString: preserveQueryString,
                                subpathMatching: subpathMatching
                            )
                            do {
                                _ = try await BulkRedirectService.shared.createRedirectListItems(
                                    accountId: accountId,
                                    listId: listId,
                                    items: [item]
                                )
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Redirect Item Added")
                                onSaved()
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(sourceUrl.trimmingCharacters(in: .whitespaces).isEmpty || targetUrl.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
