import SwiftUI

// MARK: - ResourceListView

/// The shared list page for a `ResourceSpec`: hint, optional notice, items with swipe-to-delete,
/// an add button and the shared editor. `header` adds page-specific sections above the list.
struct ResourceListView<Header: View>: View {
    @StateObject private var viewModel: ResourceListViewModel
    @State private var editing: EditTarget?
    @State private var viewing: ResourceItem?
    @State private var pendingDeletion = PendingDeletion<ResourceItem>()
    private let header: Header

    struct EditTarget: Identifiable {
        let item: ResourceItem?
        var id: String { item?.id ?? "new" }
    }

    init(spec: ResourceSpec, @ViewBuilder header: () -> Header) {
        _viewModel = StateObject(wrappedValue: ResourceListViewModel(spec: spec))
        self.header = header()
    }

    private var spec: ResourceSpec { viewModel.spec }
    /// Pages with their own sections show empty and error states inline, so the header stays visible.
    private var hasHeader: Bool { Header.self != EmptyView.self }
    private var isEmpty: Bool {
        viewModel.hasFetchedData && viewModel.items.isEmpty && viewModel.errorMessage == nil
    }

    @ViewBuilder
    private var inlineState: some View {
        if viewModel.items.isEmpty, let error = viewModel.errorMessage {
            PlanAwareErrorSection(message: error)
        } else if isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    InlineEmptyRow(spec.emptyTitle)
                    if let description = spec.emptyDescription {
                        InlineEmptyRow(description)
                    }
                }
            }
        }
    }

    var body: some View {
        List {
            if let summary = spec.hintSummary {
                FeatureHintSection(summary: summary, detail: spec.hintDetail, learnMoreURL: spec.docsURL)
            }
            if let notice = spec.notice {
                Section { ResourceNoticeRow(text: notice) }
            }
            header
            if hasHeader {
                inlineState
            }
            if !viewModel.items.isEmpty {
                Section {
                    ForEach(viewModel.items) { item in
                        row(item)
                    }
                } header: {
                    Text(verbatim: "\(viewModel.items.count)")
                        .accessibilityLabel(Text("Items"))
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            error: hasHeader || !viewModel.items.isEmpty ? nil : viewModel.errorMessage,
            isEmpty: !hasHeader && isEmpty,
            empty: EmptyStateConfig(title: spec.emptyTitle, systemImage: spec.icon, description: spec.emptyDescription),
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle(spec.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if spec.canCreate {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = EditTarget(item: nil) } label: { Image(systemName: AppSymbol.add) }
                        .accessibilityLabel(Text("Add"))
                        .accessibilityIdentifier("resource-add")
                }
            }
        }
        .sheet(item: $editing) { target in
            ResourceEditorSheet(viewModel: viewModel, item: target.item)
        }
        .sheet(item: $viewing) { item in
            ResourceDetailSheet(title: spec.itemTitle, rows: spec.detailRows(item.json))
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
        .refreshable { await viewModel.load() }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    @ViewBuilder
    private func row(_ item: ResourceItem) -> some View {
        Button {
            if spec.canEdit {
                editing = EditTarget(item: item)
            } else if !spec.detailRows(item.json).isEmpty {
                viewing = item
            }
        } label: {
            ResourceRow(title: spec.rowTitle(item.json), subtitle: spec.rowSubtitle(item.json), systemImage: spec.icon)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if spec.canDelete {
                ConfirmDeleteSwipeButton { pendingDeletion.request(item) }
            }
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

/// An orange notice such as "billed by usage", used above lists and inside editors.
struct ResourceNoticeRow: View {
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: AppSymbol.warning)
                .foregroundStyle(StatusTone.warning.textColor)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Read-only details of an item that cannot be edited in the app (logs, history).
struct ResourceDetailSheet: View {
    let title: LocalizedStringKey
    let rows: [(String, String)]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        LabeledValueRow(title: LocalizedStringKey(row.0), value: row.1, isTechnical: true)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
