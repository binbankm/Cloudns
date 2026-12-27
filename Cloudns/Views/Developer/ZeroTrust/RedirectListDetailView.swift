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
        UnifiedCardPage(onRefresh: { await fetchItems() }) {
            ResourceHeaderCard(
                systemImage: AppSymbol.redirect,
                title: list.name,
                subtitle: list.description.flatMap { $0.isEmpty ? nil : $0 }
            )
            UnifiedCardGroup {
                LabeledValueRow(title: "List ID", value: list.id, isTechnical: true)
            }

            // Inline states: full-screen empty/error covered the header and metadata.
            if hasLoaded && !isLoading && items.isEmpty {
                UnifiedCardSection(
                    title: loadError == nil ? Text("No Redirect Items") : Text("Redirect Items (\(items.count))")
                ) {
                    UnifiedCardGroup {
                        if let loadError {
                            PlanAwareErrorSection.Row(message: loadError)
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                                Task { await fetchItems() }
                            }
                        } else {
                            InlineEmptyRow("Add URL redirect rules to this list.")
                                .unifiedCardRow()
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Add Redirect Item", icon: AppSymbol.add, trailing: { RowChevron() }) {
                                showingAddSheet = true
                            }
                        }
                    }
                }
            }

            if !filteredItems.isEmpty {
                UnifiedCardSection(title: "Redirect Items (\(filteredItems.count))") {
                    UnifiedCardRows(items: filteredItems) { item in
                        redirectItemRow(item)
                            .unifiedCardRow()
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
                            .accessibilityAction(named: Text("Delete")) {
                                itemToDelete = item
                                showingDeleteConfirm = true
                                HapticManager.impact(.medium)
                            }
                    }
                }
            }
        }
        .listState(
            isLoading: isLoading && items.isEmpty,
            loadingMessage: "Loading Redirect Items…",
            isSearchEmpty: !isLoading && !items.isEmpty && filteredItems.isEmpty && !searchText.isEmpty,
            searchQuery: searchText
        )
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search Redirect Items"
        )
        .navigationTitle("Redirect List")
        .navigationBarTitleDisplayMode(.inline)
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
            AddRedirectItemSheetView(
                accountId: accountId, listId: list.id,
                existingSources: Set(items.map { $0.redirect.sourceUrl.lowercased() })
            ) {
                Task { await fetchItems() }
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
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
            }
        }
    }
}

// MARK: - AddRedirectItemSheetView (Inlined & Cohesive)

struct AddRedirectItemSheetView: View {
    let accountId: String
    let listId: String
    var existingSources: Set<String> = []
    let onSaved: () -> Void

    private var isDuplicateSource: Bool {
        existingSources.contains(sourceUrl.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    @Environment(\.dismiss) private var dismiss

    @State private var sourceUrl = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: sourceUrl),
            String(describing: targetUrl),
            String(describing: statusCode),
            String(describing: preserveQueryString),
            String(describing: subpathMatching)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var targetUrl = ""
    @State private var statusCode = 301
    @State private var preserveQueryString = false
    @State private var subpathMatching = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    DeveloperStackedFormField(
                        title: "Source URL", text: $sourceUrl,
                        prompt: "example.com/old", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    UnifiedCardDivider()
                    DeveloperStackedFormField(
                        title: "Target URL", text: $targetUrl,
                        prompt: "https://example.com/new", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                }

                UnifiedCardSection(title: "Redirect Behavior") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Status Code", icon: AppSymbol.redirect,
                            selection: statusCode,
                            options: [
                                FeatureOption(value: 301, title: "301 (Permanent)"),
                                FeatureOption(value: 302, title: "302 (Temporary)"),
                                FeatureOption(value: 307, title: "307 (Temporary Redirect)"),
                                FeatureOption(value: 308, title: "308 (Permanent Redirect)")
                            ]
                        ) { statusCode = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "Preserve Query String", icon: AppSymbol.link,
                            settingId: nil, isOn: preserveQueryString
                        ) {
                            preserveQueryString = $0
                        }
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "Enable Subpath Matching", icon: AppSymbol.forwardCircle,
                            settingId: nil, isOn: subpathMatching
                        ) {
                            subpathMatching = $0
                        }
                    }
                }

                if isDuplicateSource {
                    UnifiedCardGroup {
                        InlineEmptyRow("This source URL is already in the list.")
                            .unifiedCardRow()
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
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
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
                    .disabled(
                        sourceUrl.trimmingCharacters(in: .whitespaces).isEmpty
                            || targetUrl.trimmingCharacters(in: .whitespaces).isEmpty
                            || isDuplicateSource || isSaving
                    )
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
