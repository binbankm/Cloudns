import SwiftUI

// MARK: - ResourceListView

/// The shared list page for a `ResourceSpec`: hint, optional notice, items (long-press to
/// delete, as card pages have no swipe actions), an add button and the shared editor.
/// `header` adds page-specific card sections above the items.
struct ResourceListView<Header: View>: View {
    @StateObject private var viewModel: ResourceListViewModel
    @State private var searchText = ""
    @State private var editing: EditTarget?
    @State private var viewing: ResourceItem?
    @State private var pendingDeletion = PendingDeletion<ResourceItem>()
    private let header: Header
    /// Errors the header already explains (e.g. SaaS not enabled) are not repeated below it.
    private let suppressInlineError: ((String) -> Bool)?
    /// `false` while creating cannot work yet (e.g. the product is not enabled):
    /// the toolbar "+" and the empty-state Add stay visible but disabled, with
    /// `createDisabledReason` as their accessibility hint and empty-state note,
    /// instead of opening an editor that can only fail.
    private let isCreateEnabled: Bool
    private let createDisabledReason: LocalizedStringKey?

    struct EditTarget: Identifiable {
        let item: ResourceItem?
        var id: String { item?.id ?? "new" }
    }

    init(
        spec: ResourceSpec,
        suppressInlineError: ((String) -> Bool)? = nil,
        isCreateEnabled: Bool = true,
        createDisabledReason: LocalizedStringKey? = nil,
        @ViewBuilder header: () -> Header
    ) {
        _viewModel = StateObject(wrappedValue: ResourceListViewModel(spec: spec))
        self.suppressInlineError = suppressInlineError
        self.isCreateEnabled = isCreateEnabled
        self.createDisabledReason = createDisabledReason
        self.header = header()
    }

    private var spec: ResourceSpec { viewModel.spec }
    /// Pages with their own sections show empty and error states inline, so the header stays visible.
    private var hasHeader: Bool { Header.self != EmptyView.self }
    private var isEmpty: Bool {
        viewModel.hasFetchedData && viewModel.items.isEmpty && viewModel.errorMessage == nil
    }

    private var filteredItems: [ResourceItem] {
        viewModel.items.filter { spec.matches($0.json, query: searchText) }
    }

    private var isSearchEmpty: Bool {
        !viewModel.items.isEmpty && filteredItems.isEmpty
            && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var inlineState: some View {
        if viewModel.items.isEmpty, let error = viewModel.errorMessage,
           suppressInlineError?(error) != true {
            PlanAwareErrorSection(message: error)
        } else if isEmpty {
            UnifiedCardGroup {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    InlineEmptyRow(spec.emptyTitle)
                    if let description = spec.emptyDescription {
                        InlineEmptyRow(description)
                    }
                }
                .unifiedCardRow()
                if spec.canCreate {
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add", icon: AppSymbol.add, trailing: { EmptyView() }) {
                        editing = EditTarget(item: nil)
                    }
                    .disabled(!isCreateEnabled)
                    .accessibilityHint(!isCreateEnabled ? (createDisabledReason.map { Text($0) } ?? Text(verbatim: "")) : Text(verbatim: ""))
                    if !isCreateEnabled, let createDisabledReason {
                        UnifiedCardDivider()
                        InlineEmptyRow(createDisabledReason).unifiedCardRow()
                    }
                }
            }
        }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            if let summary = spec.hintSummary {
                FeatureHintSection(summary: summary, detail: spec.hintDetail, learnMoreURL: spec.docsURL)
            }
            if let notice = spec.notice {
                UnifiedCardGroup { ResourceNoticeRow(text: notice).unifiedCardRow() }
            }
            header
            if hasHeader {
                inlineState
                if isSearchEmpty {
                    UnifiedCardGroup { InlineEmptyRow("No Results").unifiedCardRow() }
                }
            }
            if !filteredItems.isEmpty {
                UnifiedCardRows(items: filteredItems) { item in
                    row(item)
                }
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search"
        )
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            error: hasHeader || !viewModel.items.isEmpty ? nil : viewModel.errorMessage,
            isEmpty: !hasHeader && isEmpty,
            empty: EmptyStateConfig(
                title: spec.emptyTitle, systemImage: spec.icon, description: spec.emptyDescription,
                actionTitle: spec.canCreate && isCreateEnabled ? "Add" : nil,
                action: spec.canCreate && isCreateEnabled ? { editing = EditTarget(item: nil) } : nil
            ),
            searchQuery: !hasHeader && isSearchEmpty ? searchText : nil,
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle(spec.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if spec.canCreate {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = EditTarget(item: nil) } label: { Image(systemName: AppSymbol.add) }
                        .disabled(!isCreateEnabled)
                        .accessibilityLabel(Text("Add"))
                        .accessibilityHint(!isCreateEnabled ? (createDisabledReason.map { Text($0) } ?? Text(verbatim: "")) : Text(verbatim: ""))
                        .accessibilityIdentifier("resource-add")
                }
            }
        }
        .sheet(item: $editing) { target in
            ResourceEditorSheet(viewModel: viewModel, item: target.item)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $viewing) { item in
            ResourceDetailSheet(viewModel: viewModel, item: item)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            Text("Delete"),
            isPresented: $pendingDeletion.isPresented,
            titleVisibility: .visible,
            presenting: pendingDeletion.item
        ) { item in
            Button(role: .destructive) {
                Task { await confirmDelete(item) }
            } label: {
                Text("Delete '\(spec.rowTitle(item.json))'")
            }
            Button("Cancel", role: .cancel) { pendingDeletion.cancel() }
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    @ViewBuilder
    private func row(_ item: ResourceItem) -> some View {
        let hasDetails = !spec.detailRows(item.json).isEmpty
        // A row that opens nothing is not drawn as a button. Items with read-only details
        // (verification records, validation errors) open the detail sheet first even when
        // they are also editable — editing stays one tap away inside the sheet and in the
        // context menu — so those details are never hidden behind the editor.
        // Deletion was a swipe action in the list; on a card page it lives in the
        // long-press menu and as a VoiceOver custom action, still behind the same
        // confirmation dialog.
        if spec.canEdit || hasDetails {
            Button {
                if hasDetails {
                    viewing = item
                } else {
                    editing = EditTarget(item: item)
                }
            } label: {
                HStack(spacing: DesignTokens.Spacing.md) {
                    ResourceRow(title: spec.rowTitle(item.json), subtitle: spec.rowSubtitle(item.json), systemImage: spec.icon)
                    RowChevron()
                }
                .unifiedCardRow()
            }
            .buttonStyle(.plain)
            .contextMenu {
                if hasDetails {
                    Button { viewing = item } label: { Label("Details", systemImage: AppSymbol.info) }
                }
                if spec.canEdit {
                    Button { editing = EditTarget(item: item) } label: { Label("Edit", systemImage: AppSymbol.edit) }
                }
                if spec.canDelete {
                    Divider()
                    Button(role: .destructive) { pendingDeletion.request(item) } label: {
                        Label("Delete", systemImage: AppSymbol.delete)
                    }
                }
            }
            .modifier(DeleteAccessibilityAction(isEnabled: spec.canDelete) { pendingDeletion.request(item) })
        } else {
            ResourceRow(title: spec.rowTitle(item.json), subtitle: spec.rowSubtitle(item.json), systemImage: spec.icon)
                .unifiedCardRow()
                .contextMenu {
                    if spec.canDelete {
                        Button(role: .destructive) { pendingDeletion.request(item) } label: {
                            Label("Delete", systemImage: AppSymbol.delete)
                        }
                    }
                }
                .modifier(DeleteAccessibilityAction(isEnabled: spec.canDelete) { pendingDeletion.request(item) })
        }
    }

    private func confirmDelete(_ item: ResourceItem) async {
        _ = pendingDeletion.confirm()
        if let error = await viewModel.delete(item) {
            ToastManager.shared.showError(raw: error)
        } else {
            ToastManager.shared.showSuccess("Deleted")
        }
    }
}

extension ResourceListView where Header == EmptyView {
    init(spec: ResourceSpec) {
        self.init(spec: spec) { EmptyView() }
    }
}

// MARK: - Rows

struct ResourceRow: View {
    let title: String
    let subtitle: String?
    let systemImage: String

    var body: some View {
        IconListRow(
            title: Text(verbatim: title),
            subtitle: subtitle.map { Text(verbatim: $0) },
            systemImage: systemImage
        )
    }
}

/// An orange notice such as "billed by usage", used above card lists and inside editors.
/// Plain row: the caller adds `unifiedCardRow()` inside its card group.
struct ResourceNoticeRow: View {
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.iconText) {
            Image(systemName: AppSymbol.warning)
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(StatusTone.warning.textColor)
                .frame(width: DesignTokens.Icon.Spec.listRow.columnWidth)
                .accessibilityHidden(true)
            Text(text)
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Read-only details of an item (verification records, validation errors, logs, history).
/// Editable items reach the editor from here, so opening details never blocks editing;
/// rows are read from the view model's current copy, so they refresh after an edit saves.
struct ResourceDetailSheet: View {
    @ObservedObject var viewModel: ResourceListViewModel
    let item: ResourceItem
    @State private var showingEditor = false
    @Environment(\.dismiss) private var dismiss

    private var spec: ResourceSpec { viewModel.spec }
    private var currentItem: ResourceItem {
        viewModel.items.first { $0.id == item.id } ?? item
    }

    /// Identical label/value pairs appear once, in first-seen order.
    private var uniqueRows: [(String, String)] {
        var seen = Set<String>()
        return spec.detailRows(currentItem.json)
            .filter { seen.insert("\($0.0)\u{1}\($0.1)").inserted }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    if uniqueRows.isEmpty {
                        InlineEmptyRow("No Details Available").unifiedCardRow()
                    } else {
                        ForEach(Array(uniqueRows.enumerated()), id: \.offset) { index, row in
                            LabeledValueRow(title: LocalizedStringKey(row.0), value: row.1, isTechnical: true)
                            if index < uniqueRows.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
            .navigationTitle(spec.itemTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if spec.canEdit {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Edit") { showingEditor = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingEditor) {
                ResourceEditorSheet(viewModel: viewModel, item: currentItem)
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

/// VoiceOver custom action for the delete entry of a card row's long-press
/// menu, installed only when the spec allows deletion.
private struct DeleteAccessibilityAction: ViewModifier {
    let isEnabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.accessibilityAction(named: Text("Delete")) { action() }
        } else {
            content
        }
    }
}
