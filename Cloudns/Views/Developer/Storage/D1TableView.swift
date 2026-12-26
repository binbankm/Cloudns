import Combine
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

    init(accountId: String, databaseId: String, tableName: String) {
        self.accountId = accountId
        self.databaseId = databaseId
        self.tableName = tableName
        _viewModel = StateObject(wrappedValue: D1TableViewModel(accountId: accountId, databaseId: databaseId, tableName: tableName))
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()

            VStack(spacing: 0) {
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
        }
        .confirmationDialog("Delete Row", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: rowToDelete) { row in
            Button("Delete Row", role: .destructive) {
                if let rowid = row["_rowid_"] {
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
        HStack(spacing: 12) {
            Label("\(viewModel.columns.count) Columns", systemImage: AppSymbol.columns)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer()

            Picker("View", selection: $displayMode) {
                Image(systemName: AppSymbol.cards).tag(D1DisplayMode.cards)
                Image(systemName: AppSymbol.tableFill).tag(D1DisplayMode.table)
            }
            .pickerStyle(.segmented)
            .frame(width: 90)

            Spacer()

            Label("\(viewModel.totalRowCount) Total Rows", systemImage: AppSymbol.rows)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, LayoutSpacing.page)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private var paginationFooter: some View {
        HStack {
            Button {
                Task { await viewModel.prevPage() }
            } label: {
                Image(systemName: AppSymbol.back)
                    .frame(minWidth: LayoutSpacing.minTapTarget, minHeight: LayoutSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Previous Page"))
            .disabled(viewModel.currentPage <= 1 || viewModel.isLoading)

            Spacer()

            Text("Page \(viewModel.currentPage) of \(viewModel.totalPages)")
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                Task { await viewModel.nextPage() }
            } label: {
                Image(systemName: AppSymbol.disclosure)
                    .frame(minWidth: LayoutSpacing.minTapTarget, minHeight: LayoutSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Next Page"))
            .disabled(viewModel.currentPage >= viewModel.totalPages || viewModel.isLoading)
        }
        .padding(.horizontal, LayoutSpacing.page)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground))
    }

    // MARK: - 1. Cards View

    private var cardsView: some View {
        ScrollView {
            LazyVStack(spacing: LayoutSpacing.grid) {
                ForEach(viewModel.rowItems) { item in
                    D1CardRowCard(
                        item: item,
                        columns: viewModel.columns,
                        onEdit: { editorContext = .edit(row: item.values) },
                        onDelete: {
                            rowToDelete = item.values
                            showingDeleteAlert = true
                        }
                    )
                }
            }
            .padding(LayoutSpacing.page)
        }
    }

    // MARK: - 2. Table Grid View

    private var tableView: some View {
        ScrollView([.horizontal, .vertical], showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                // Header Row
                HStack(spacing: 0) {
                    Text(verbatim: "#")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 50, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)

                    ForEach(viewModel.columns) { col in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(col.name)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.primary)
                                if col.isPrimaryKey {
                                    Image(systemName: AppSymbol.key)
                                        .font(.caption2)
                                        .foregroundStyle(.tint)
                                }
                            }
                            Text(col.type)
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: 140, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                    }
                }
                .background(Color(.tertiarySystemGroupedBackground))

                Divider()

                // Data Rows
                ForEach(Array(viewModel.rowItems.enumerated()), id: \.element.id) { index, item in
                    let row = item.values
                    Button {
                        editorContext = .edit(row: row)
                    } label: {
                        HStack(spacing: 0) {
                            Text(item.rowid ?? "\(index + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 50, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 8)

                            ForEach(viewModel.columns) { col in
                                let cellValue = row[col.name] ?? "NULL"
                                Text(cellValue)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(cellValue == "NULL" ? .secondary : .primary)
                                    .frame(width: 140, alignment: .leading)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 8)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .background(index % 2 == 0 ? Color.clear : Color(.secondarySystemGroupedBackground))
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
    }
}

// MARK: - D1CardRowCard

private struct D1CardRowCard: View {
    let item: D1TableRow
    let columns: [D1ColumnInfo]
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let row = item.values
        VStack(alignment: .leading, spacing: LayoutSpacing.grid) {
            // Card Header
            HStack(spacing: LayoutSpacing.grid) {
                Label("Row #\(item.rowid ?? item.id)", systemImage: AppSymbol.number)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    onEdit()
                } label: {
                    Image(systemName: AppSymbol.edit)
                        .font(.body)
                        .foregroundStyle(.tint)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Edit"))
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Image(systemName: AppSymbol.delete)
                        .font(.body)
                        .foregroundStyle(StatusTone.error.textColor)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("Delete"))
                .buttonStyle(.plain)
            }

            Divider()

            // Field Rows
            ForEach(columns) { col in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(col.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            if col.isPrimaryKey {
                                Image(systemName: AppSymbol.key)
                                    .font(.caption2)
                                    .foregroundStyle(.tint)
                            }
                        }
                        Text(col.type)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 110, alignment: .leading)

                    let cellVal = row[col.name] ?? "NULL"
                    Text(cellVal)
                        .font(.callout.monospaced())
                        .foregroundStyle(cellVal == "NULL" ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(LayoutSpacing.cardPadding)
        .adaptiveCardSurface()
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
