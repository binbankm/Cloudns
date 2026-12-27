import Foundation
import SwiftUI

// MARK: - D1TableView

// Apple HIG Compliant Cloudflare D1 Table Data Explorer & Row Grid

struct D1TableView: View {
    let accountId: String
    let databaseId: String
    let tableName: String

    @StateObject private var viewModel: D1TableViewModel
    @State private var displayMode: D1DisplayMode = .cards
    @State private var editorContext: D1RowContext?
    @State private var rowToDelete: [String: String]?
    @State private var showingDeleteAlert = false
    @ScaledMetric(relativeTo: .caption) private var columnWidth: CGFloat = DesignTokens.Layout.tableColumnWidth
    @ScaledMetric(relativeTo: .caption) private var columnLabelWidth: CGFloat = DesignTokens.Layout.tableColumnLabelWidth

    init(accountId: String, databaseId: String, tableName: String) {
        self.accountId = accountId
        self.databaseId = databaseId
        self.tableName = tableName
        _viewModel = StateObject(wrappedValue: D1TableViewModel(accountId: accountId, databaseId: databaseId, tableName: tableName))
    }

    var body: some View {
        ZStack {
            DesignTokens.Colors.page.ignoresSafeArea()

            VStack(spacing: DesignTokens.Spacing.none) {
                // Table stats & Display Mode Bar
                topStatsBar

                Divider()

                if displayMode == .cards {
                    cardsView
                } else {
                    tableView
                }

                // Pagination Footer
                if viewModel.totalPages > 1 {
                    paginationFooter
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .listState(
            isLoading: viewModel.isLoading && !viewModel.hasFetchedData,
            loadingMessage: "Loading Table Data…",
            isEmpty: viewModel.rows.isEmpty && viewModel.hasFetchedData && viewModel.errorMessage == nil,
            emptyTitle: "Empty Table",
            emptySystemImage: AppSymbol.table,
            emptyDescription: "Table '\(tableName)' has no data rows.",
            emptyActionTitle: "Insert Row",
            emptyAction: { editorContext = .insert },
            errorMessage: viewModel.rows.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.loadTable() } }
        )
        .navigationTitle(tableName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorContext = .insert
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Insert Row")
            }
        }
        .sheet(item: $editorContext) { context in
            D1RowEditorView(
                viewModel: viewModel,
                existingRow: context.row
            )
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Row", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: rowToDelete) { row in
            Button("Delete Row", role: .destructive) {
                if row["_rowid_"] == nil {
                    ToastManager.shared.showError("Failed to Delete Row")
                    HapticManager.notification(.error)
                } else if let rowid = row["_rowid_"] {
                    Task {
                        let success = await viewModel.deleteRow(rowid: rowid)
                        if success {
                            ToastManager.shared.showSuccess("Row Deleted")
                            HapticManager.notification(.success)
                        } else {
                            ToastManager.shared.showError("Failed to Delete Row")
                            HapticManager.notification(.error)
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { row in
            let rowIdVal = row["_rowid_"] ?? "-"
            Text("Are you sure you want to delete row with rowid '\(rowIdVal)'?")
        }
        .refreshable {
            await viewModel.loadTable()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.loadTable()
            }
        }
    }

    // MARK: - Subviews

    private var topStatsBar: some View {
        ViewThatFits(in: .horizontal) {
            statsBarContent
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    columnsLabel
                    Spacer()
                    rowsLabel
                }
                displayModePicker
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.page)
        .padding(.vertical, DesignTokens.Spacing.md)
        .background(DesignTokens.Colors.card)
    }

    private var columnsLabel: some View {
        Label("\(viewModel.columns.count) Columns", systemImage: AppSymbol.columns)
            .font(DesignTokens.Typography.footnote)
            .foregroundStyle(.secondary)
    }

    private var rowsLabel: some View {
        Label("\(viewModel.totalRowCount) Total Rows", systemImage: AppSymbol.rows)
            .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
            .foregroundStyle(.primary)
    }

    private var displayModePicker: some View {
        Picker("View", selection: $displayMode) {
            Image(systemName: AppSymbol.cards).tag(D1DisplayMode.cards)
            Image(systemName: AppSymbol.tableFill).tag(D1DisplayMode.table)
        }
        .pickerStyle(.segmented)
        .frame(minWidth: DesignTokens.Layout.tableSegmentedMinWidth)
        .accessibilityLabel(Text("View"))
    }

    private var statsBarContent: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            columnsLabel
            Spacer()
            displayModePicker
            Spacer()
            rowsLabel
        }
    }

    private var paginationFooter: some View {
        HStack {
            Button {
                Task { await viewModel.prevPage() }
            } label: {
                Image(systemName: AppSymbol.back)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Previous Page"))
            .disabled(viewModel.currentPage <= 1 || viewModel.isLoading)

            Spacer()

            Text("Page \(viewModel.currentPage) of \(viewModel.totalPages)")
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                Task { await viewModel.nextPage() }
            } label: {
                Image(systemName: AppSymbol.disclosure)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Next Page"))
            .disabled(viewModel.currentPage >= viewModel.totalPages || viewModel.isLoading)
        }
        .padding(.horizontal, DesignTokens.Spacing.page)
        .padding(.vertical, DesignTokens.Spacing.sm)
        .background(DesignTokens.Colors.card)
    }

    // MARK: - 1. Cards View

    private var cardsView: some View {
        ScrollView {
            // Data-dense rows share one unified card; the grid mode below
            // stays a plain table (column alignment would break in cards).
            UnifiedCardGroup {
                ForEach(Array(viewModel.rowItems.enumerated()), id: \.element.id) { index, item in
                    D1CardRowCard(
                        item: item,
                        columns: viewModel.columns,
                        onEdit: { editorContext = .edit(row: item.values) },
                        onDelete: {
                            rowToDelete = item.values
                            showingDeleteAlert = true
                        }
                    )
                    if index < viewModel.rowItems.count - 1 {
                        UnifiedCardDivider()
                    }
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.top, DesignTokens.Spacing.md)
            .padding(.bottom, DesignTokens.Spacing.tabBarClearance)
            .readableContentWidth()
        }
    }

    // MARK: - 2. Table Grid View

    private var tableView: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
                // Header Row
                HStack(spacing: DesignTokens.Spacing.none) {
                    Text(verbatim: "#")
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: DesignTokens.Layout.tableIndexColumnWidth, alignment: .leading)
                        .padding(.horizontal, DesignTokens.Spacing.md)
                        .padding(.vertical, DesignTokens.Spacing.lg)

                    ForEach(viewModel.columns) { col in
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                            HStack(spacing: DesignTokens.Spacing.xs) {
                                Text(col.name)
                                    .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                                    .foregroundStyle(.primary)
                                if col.isPrimaryKey {
                                    Image(systemName: AppSymbol.key)
                                        .font(DesignTokens.Typography.caption2)
                                        .foregroundStyle(.tint)
                                }
                            }
                            Text(col.type)
                                .font(DesignTokens.Typography.caption.monospaced().weight(DesignTokens.Weight.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: columnWidth, alignment: .leading)
                        .padding(.horizontal, DesignTokens.Spacing.md)
                        .padding(.vertical, DesignTokens.Spacing.lg)
                    }
                }
                .background(DesignTokens.Colors.card)

                Divider()

                // Data Rows
                ForEach(Array(viewModel.rowItems.enumerated()), id: \.element.id) { index, item in
                    let row = item.values
                    Button {
                        editorContext = .edit(row: row)
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.none) {
                            Text(item.rowid ?? "\(index + 1)")
                                .font(DesignTokens.Typography.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: DesignTokens.Layout.tableIndexColumnWidth, alignment: .leading)
                                .padding(.horizontal, DesignTokens.Spacing.md)
                                .padding(.vertical, DesignTokens.Spacing.md)

                            ForEach(viewModel.columns) { col in
                                let cellValue = row[col.name] ?? "NULL"
                                Text(cellValue)
                                    .font(DesignTokens.Typography.caption.monospaced())
                                    .foregroundStyle(cellValue == "NULL" ? .secondary : .primary)
                                    .frame(width: columnWidth, alignment: .leading)
                                    .lineLimit(1)
                                    .padding(.horizontal, DesignTokens.Spacing.md)
                                    .padding(.vertical, DesignTokens.Spacing.md)
                            }
                        }
                        .frame(minHeight: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .background(index % 2 == 0 ? Color.clear : DesignTokens.Colors.card)
                    .contextMenu {
                        Button {
                            editorContext = .edit(row: row)
                        } label: {
                            Label("Edit Row", systemImage: AppSymbol.edit)
                        }

                        Button(role: .destructive) {
                            rowToDelete = row
                            showingDeleteAlert = true
                        } label: {
                            Label("Delete Row", systemImage: AppSymbol.delete)
                        }
                    }

                    Divider()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .tabBarBottomClearance()
    }
}

// MARK: - D1CardRowCard

private struct D1CardRowCard: View {
    @ScaledMetric(relativeTo: .caption) private var columnLabelWidth: CGFloat = DesignTokens.Layout.tableColumnLabelWidth
    let item: D1TableRow
    let columns: [D1ColumnInfo]
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let row = item.values
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.grid) {
            // Card Header
            HStack(spacing: DesignTokens.Spacing.grid) {
                Label("Row #\(item.rowid ?? item.id)", systemImage: AppSymbol.number)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    onEdit()
                } label: {
                    Image(systemName: AppSymbol.edit)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(.tint)
                        .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Edit"))
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: AppSymbol.delete)
                        .font(DesignTokens.Typography.body)
                        .foregroundStyle(StatusTone.error.textColor)
                        .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Delete"))
                .buttonStyle(.plain)
            }

            Divider()

            // Field Rows
            ForEach(columns) { col in
                HStack(alignment: .top, spacing: DesignTokens.Spacing.md) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                        HStack(spacing: DesignTokens.Spacing.xs) {
                            Text(col.name)
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                                .foregroundStyle(.primary)
                            if col.isPrimaryKey {
                                Image(systemName: AppSymbol.key)
                                    .font(DesignTokens.Typography.caption2)
                                    .foregroundStyle(.tint)
                            }
                        }
                        Text(col.type)
                            .font(DesignTokens.Typography.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: columnLabelWidth, alignment: .leading)

                    let cellVal = row[col.name] ?? "NULL"
                    Text(cellVal)
                        .font(DesignTokens.Typography.callout.monospaced())
                        .foregroundStyle(cellVal == "NULL" ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.vertical, DesignTokens.Spacing.xxs)
            }
        }
        .unifiedCardRow()
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label("Edit Row", systemImage: AppSymbol.edit)
            }

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete Row", systemImage: AppSymbol.delete)
            }
        }
    }
}
