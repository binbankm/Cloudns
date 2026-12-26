import SwiftUI

// MARK: - D1ConsoleView

// Apple HIG Compliant Cloudflare D1 Serverless SQL Query Console & Schema Explorer

struct D1ConsoleView: View {
    let accountId: String
    let database: D1Database
    @StateObject private var viewModel: D1ConsoleViewModel
    @FocusState private var isEditorFocused: Bool

    init(accountId: String, database: D1Database) {
        self.accountId = accountId
        self.database = database
        _viewModel = StateObject(wrappedValue: D1ConsoleViewModel(accountId: accountId, database: database))
    }

    var body: some View {
        List {
            // MARK: - DB Summary

            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.database,
                    title: database.name,
                    subtitle: database.uuid
                )
                .cardListRow()
            }

            if database.fileSize != nil {
                Section("Database Overview") {
                    LabeledValueRow(title: "Storage Size", value: database.formattedSize, isTechnical: true)
                }
            }

            // MARK: - Database Tables

            Section("Database Tables (\(viewModel.tables.count))") {
                if viewModel.isLoadingTables && viewModel.tables.isEmpty {
                    ToolLoadingRow(message: "Loading Tables…")
                } else if viewModel.tables.isEmpty, let err = viewModel.tablesError {
                    PlanAwareErrorSection.Row(message: err)
                    FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                        Task { await viewModel.fetchTables() }
                    }
                } else if viewModel.tables.isEmpty {
                    InlineEmptyRow("No tables found. Create a table using SQL below.")
                } else {
                    ForEach(viewModel.tables, id: \.self) { tableName in
                        NavigationLink {
                            D1TableView(accountId: accountId, databaseId: database.uuid, tableName: tableName)
                        } label: {
                            IconListRow(
                                title: Text(verbatim: tableName),
                                systemImage: AppSymbol.table
                            )
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(tableName, toast: "Table Name Copied")
                            } label: {
                                Label("Copy Table Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                // Quote the identifier; table names may contain spaces/quotes.
                                let quoted = "\"" + tableName.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                                viewModel.sqlInput = "SELECT * FROM \(quoted) LIMIT 20;"
                                HapticManager.selection()
                            } label: {
                                Label("Query Table", systemImage: AppSymbol.resume)
                            }
                        }
                    }
                }
            }

            // MARK: - SQL Query Editor

            Section("SQL Query Console") {
                // Preset names are localization keys; resolve them so chips stay translated.
                ToolPresetChips(
                    presets: viewModel.sqlPresets.map { String(localized: String.LocalizationValue($0.name)) },
                    selected: viewModel.sqlPresets.first { $0.sql == viewModel.sqlInput }
                        .map { String(localized: String.LocalizationValue($0.name)) }
                ) { name in
                    if let preset = viewModel.sqlPresets.first(
                        where: { String(localized: String.LocalizationValue($0.name)) == name }
                    ) {
                        viewModel.sqlInput = preset.sql
                    }
                }

                TextEditor(text: $viewModel.sqlInput)
                    .font(.callout.monospaced())
                    .frame(minHeight: 90)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($isEditorFocused)

                ToolRunButton(
                    title: "Execute SQL", systemImage: AppSymbol.run,
                    isRunning: viewModel.isExecuting,
                    isDisabled: viewModel.sqlInput.isEmpty
                ) {
                    isEditorFocused = false
                    Task {
                        await viewModel.runQuery()
                        if viewModel.queryResult != nil {
                            ToastManager.shared.showSuccess("Query Executed")
                            HapticManager.notification(.success)
                        } else if viewModel.errorMessage != nil {
                            ToastManager.shared.showError("Query Failed")
                            HapticManager.notification(.error)
                        }
                    }
                }
            }

            // MARK: - Results

            if let result = viewModel.queryResult {
                Section {
                    if result.rows.isEmpty {
                        InlineEmptyRow("Query executed successfully. 0 rows returned.")
                    } else {
                        ForEach(Array(result.rows.enumerated()), id: \.offset) { _, row in
                            VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
                                ForEach(result.columns, id: \.self) { col in
                                    HStack(alignment: .top, spacing: LayoutSpacing.grid) {
                                        Text(verbatim: col)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                            .frame(width: 110, alignment: .leading)

                                        Text(verbatim: row[col] ?? "null")
                                            .font(.callout.monospaced())
                                            .foregroundStyle(row[col] == nil ? .secondary : .primary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                            .padding(.vertical, LayoutSpacing.textStack)
                        }
                    }
                } header: {
                    HStack {
                        Text("Query Results (\(result.rows.count) rows)")
                        Spacer()
                        Text("\(result.durationMs.formatted(.number.precision(.fractionLength(1)))) ms")
                            .capsuleBadge(.neutral)
                    }
                }
            } else if let error = viewModel.errorMessage {
                PlanAwareErrorSection(message: error)
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .refreshable {
            await viewModel.fetchTables()
        }
        .navigationTitle(database.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.fetchTables()
        }
    }
}
