import SwiftUI

// MARK: - D1ConsoleView

// Apple HIG Compliant Cloudflare D1 Serverless SQL Query Console & Schema Explorer

struct D1ConsoleView: View {
    let accountId: String
    let database: D1Database
    @StateObject private var viewModel: D1ConsoleViewModel
    @FocusState private var isEditorFocused: Bool
    @State private var showingDestructiveConfirm = false
    @State private var pendingSQLReplacement: String?
    @ScaledMetric(relativeTo: .caption) private var columnLabelWidth: CGFloat = DesignTokens.Layout.tableColumnLabelWidth

    /// Statements that can destroy or rewrite data need an explicit confirm.
    private var isDestructiveSQL: Bool {
        let sql = viewModel.sqlInput.uppercased()
        return ["DROP ", "DELETE ", "TRUNCATE", "ALTER ", "UPDATE ", "REPLACE "]
            .contains { sql.contains($0) }
    }

    private func requestReplacement(with sql: String) {
        let current = viewModel.sqlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPreset = viewModel.sqlPresets.contains { $0.sql == viewModel.sqlInput }
        if current.isEmpty || isPreset || viewModel.sqlInput == sql {
            viewModel.sqlInput = sql
        } else {
            // Never silently discard a hand-written draft.
            pendingSQLReplacement = sql
        }
    }

    init(accountId: String, database: D1Database) {
        self.accountId = accountId
        self.database = database
        _viewModel = StateObject(wrappedValue: D1ConsoleViewModel(accountId: accountId, database: database))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchTables() }) {
            // MARK: - DB Summary

            ResourceHeaderCard(
                systemImage: AppSymbol.database,
                title: database.name,
                subtitle: database.fileSize == nil ? nil : database.formattedSize,
                copyValuesTitle: "Database ID",
                copyValues: [HeaderCopyValue(value: database.uuid, copiedToast: "Copied")]
            )

            // MARK: - Database Tables

            UnifiedCardSection(title: "Database Tables (\(viewModel.tables.count))") {
                if viewModel.isLoadingTables && viewModel.tables.isEmpty {
                    UnifiedCardGroup {
                        ToolLoadingRow(message: "Loading Tables…")
                    }
                } else if viewModel.tables.isEmpty, let err = viewModel.tablesError {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: err)
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await viewModel.fetchTables() }
                        }
                    }
                } else if viewModel.tables.isEmpty {
                    UnifiedCardGroup {
                        InlineEmptyRow("No tables found. Create a table using SQL below.")
                            .unifiedCardRow()
                    }
                } else {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.tables.enumerated()), id: \.element) { index, tableName in
                            NavigationLink {
                                D1TableView(accountId: accountId, databaseId: database.uuid, tableName: tableName)
                            } label: {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    IconListRow(
                                        title: Text(verbatim: tableName),
                                        systemImage: AppSymbol.table
                                    )
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(tableName, toast: "Table Name Copied")
                                } label: {
                                    Label("Copy Table Name", systemImage: AppSymbol.copy)
                                }

                                Button {
                                    // Quote the identifier; table names may contain spaces/quotes.
                                    let quoted = "\"" + tableName.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                                    requestReplacement(with: "SELECT * FROM \(quoted) LIMIT 20;")
                                    HapticManager.selection()
                                } label: {
                                    Label("Query Table", systemImage: AppSymbol.resume)
                                }
                            }
                            if index < viewModel.tables.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }

            // MARK: - SQL Query Editor

            UnifiedCardSection(title: "SQL Query Console") {
                UnifiedCardGroup {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
                        // Preset names are localization keys; resolve them so chips stay translated.
                        ToolPresetChips(
                            presets: viewModel.sqlPresets.map { String(localized: String.LocalizationValue($0.name)) },
                            selected: viewModel.sqlPresets.first { $0.sql == viewModel.sqlInput }
                                .map { String(localized: String.LocalizationValue($0.name)) }
                        ) { name in
                            if let preset = viewModel.sqlPresets.first(
                                where: { String(localized: String.LocalizationValue($0.name)) == name }
                            ) {
                                requestReplacement(with: preset.sql)
                            }
                        }
                        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                        .padding(.top, DesignTokens.Spacing.cardPadding)
                        .padding(.bottom, DesignTokens.Spacing.md)

                        TextEditor(text: $viewModel.sqlInput)
                            .scrollContentBackground(.hidden)
                            .font(DesignTokens.Typography.callout.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($isEditorFocused)
                            .padding(.horizontal, DesignTokens.Spacing.cardPadding)

                        ToolRunButton(
                            title: "Execute SQL", systemImage: AppSymbol.run,
                            isRunning: viewModel.isExecuting,
                            isDisabled: viewModel.sqlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            disabledHint: "Enter a SQL statement to execute."
                        ) {
                            isEditorFocused = false
                            if isDestructiveSQL {
                                showingDestructiveConfirm = true
                            } else {
                                runQuery()
                            }
                        }
                    }
                }
            }

            // MARK: - Results

            if let result = viewModel.queryResult {
                UnifiedCardSection(
                    title: "Query Results (\(result.rows.count) rows)",
                    trailing: {
                        Text("\(result.durationMs.formatted(.number.precision(.fractionLength(1)))) ms")
                            .capsuleBadge(.neutral)
                    }
                ) {
                    UnifiedCardGroup {
                        if result.rows.isEmpty {
                            InlineEmptyRow("Query executed successfully. 0 rows returned.")
                                .unifiedCardRow()
                        } else {
                            ForEach(Array(result.rows.enumerated()), id: \.offset) { index, row in
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                                    ForEach(result.columns, id: \.self) { col in
                                        HStack(alignment: .top, spacing: DesignTokens.Spacing.grid) {
                                            Text(verbatim: col)
                                                .font(DesignTokens.Typography.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                                .frame(width: columnLabelWidth, alignment: .leading)

                                            Text(verbatim: row[col] ?? "null")
                                                .font(DesignTokens.Typography.callout.monospaced())
                                                .foregroundStyle(row[col] == nil ? .secondary : .primary)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .textSelection(.enabled)
                                        }
                                    }
                                }
                                .unifiedCardRow()
                                if index < result.rows.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }
            } else if let error = viewModel.errorMessage {
                PlanAwareErrorSection(message: error)
            }
        }
        .keyboardDismissible()
        .navigationTitle("D1 Database")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.fetchTables()
        }
        .confirmationDialog("Run this SQL?", isPresented: $showingDestructiveConfirm, titleVisibility: .visible) {
            Button("Execute", role: .destructive) { runQuery() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This statement can modify or delete data. This cannot be undone.")
        }
        .confirmationDialog(
            "Replace current SQL?",
            isPresented: Binding(
                get: { pendingSQLReplacement != nil },
                set: { if !$0 { pendingSQLReplacement = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Replace", role: .destructive) {
                if let sql = pendingSQLReplacement { viewModel.sqlInput = sql }
                pendingSQLReplacement = nil
            }
            Button("Keep Editing", role: .cancel) { pendingSQLReplacement = nil }
        } message: {
            Text("Your current SQL will be discarded.")
        }
    }

    private func runQuery() {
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
