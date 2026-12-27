import SwiftUI

// MARK: - KVBrowserView

// Apple HIG Compliant Cloudflare Workers KV & D1 SQL Storage Hub

struct KVBrowserView: View {
    let accountId: String
    @StateObject private var viewModel: KVViewModel

    @State private var showingCreateKVSheet = false
    @State private var showingCreateD1Sheet = false
    @State private var namespaceToDelete: KVNamespace?
    @State private var showingDeleteKVAlert = false
    @State private var databaseToDelete: D1Database?
    @State private var showingDeleteD1Alert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: KVViewModel(accountId: accountId))
    }

    /// Whether the list for the selected segment (0 = KV, 1 = D1) has no items at all.
    private var selectedSegmentIsEmpty: Bool {
        switch viewModel.selectedSegment {
        case 0: return viewModel.namespaces.isEmpty
        case 1: return viewModel.d1Databases.isEmpty
        default: return false
        }
    }

    private var emptyDescription: LocalizedStringKey {
        viewModel.selectedSegment == 0
            ? "You haven't created any Workers KV namespaces in this account yet."
            : "You haven't created any Cloudflare D1 SQL databases in this account yet."
    }

    var body: some View {
        // LocalizedStringKey so the segment titles are translated (a plain String renders verbatim).
        let kvTitle: LocalizedStringKey = viewModel.hasFetchedData ? "KV Namespaces (\(viewModel.namespaces.count))" : "KV Namespaces"
        let d1Title: LocalizedStringKey = viewModel.hasFetchedData ? "D1 Databases (\(viewModel.d1Databases.count))" : "D1 Databases"

        VStack(spacing: DesignTokens.Spacing.none) {
            Picker("Storage", selection: $viewModel.selectedSegment) {
                Text(kvTitle).tag(0)
                Text(d1Title).tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.page)
            .onChange(of: viewModel.selectedSegment) { _ in
                HapticManager.selection()
            }

            contentView
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .navigationTitle("KV & D1")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if viewModel.selectedSegment == 0 {
                        showingCreateKVSheet = true
                    } else {
                        showingCreateD1Sheet = true
                    }
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create Storage")
            }
        }
        .sheet(isPresented: $showingCreateKVSheet) {
            KVCreateNamespaceSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingCreateD1Sheet) {
            D1CreateDatabaseSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete KV Namespace", isPresented: $showingDeleteKVAlert, titleVisibility: .visible, presenting: namespaceToDelete) { ns in
            Button("Delete '\(ns.title)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteNamespace(namespaceId: ns.id)
                        ToastManager.shared.showSuccess("KV Namespace Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Namespace")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ns in
            Text("Are you sure you want to delete namespace '\(ns.title)'? All keys in this namespace will be permanently lost.")
        }
        .confirmationDialog("Delete D1 Database", isPresented: $showingDeleteD1Alert, titleVisibility: .visible, presenting: databaseToDelete) { db in
            Button("Delete '\(db.name)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteDatabase(databaseId: db.uuid)
                        ToastManager.shared.showSuccess("D1 Database Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Database")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { db in
            Text("Are you sure you want to delete database '\(db.name)'? All tables and data will be permanently dropped.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchData() }) {
            if viewModel.selectedSegment == 0 {
                if !viewModel.namespaces.isEmpty {
                    UnifiedCardRows(items: viewModel.namespaces) { ns in
                        NavigationLink {
                            KVNamespaceKeysView(accountId: accountId, namespace: ns)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                kvRow(ns)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(ns.title, toast: "Namespace Title Copied")
                            } label: {
                                Label("Copy Title", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(ns.id, toast: "Namespace ID Copied")
                            } label: {
                                Label("Copy ID", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                namespaceToDelete = ns
                                showingDeleteKVAlert = true
                            } label: {
                                Label("Delete Namespace", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            namespaceToDelete = ns
                            showingDeleteKVAlert = true
                        }
                    }
                }
            } else {
                if !viewModel.d1Databases.isEmpty {
                    UnifiedCardRows(items: viewModel.d1Databases) { db in
                        NavigationLink {
                            D1ConsoleView(accountId: accountId, database: db)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                d1Row(db)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(db.name, toast: "Database Name Copied")
                            } label: {
                                Label("Copy Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(db.uuid, toast: "Database UUID Copied")
                            } label: {
                                Label("Copy UUID", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                databaseToDelete = db
                                showingDeleteD1Alert = true
                            } label: {
                                Label("Delete Database", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            databaseToDelete = db
                            showingDeleteD1Alert = true
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .listState(
            isLoading: viewModel.isLoading && selectedSegmentIsEmpty,
            loadingMessage: "Loading Storage…",
            isEmpty: viewModel.hasFetchedData && selectedSegmentIsEmpty,
            emptyTitle: viewModel.selectedSegment == 0 ? "No KV Namespaces" : "No D1 Databases",
            emptySystemImage: viewModel.selectedSegment == 0 ? AppSymbol.key : AppSymbol.database,
            emptyDescription: emptyDescription,
            emptyActionTitle: viewModel.selectedSegment == 0 ? "Create Namespace" : "Create Database",
            emptyAction: {
                if viewModel.selectedSegment == 0 {
                    showingCreateKVSheet = true
                } else {
                    showingCreateD1Sheet = true
                }
            },
            errorMessage: selectedSegmentIsEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
    }

    @ViewBuilder
    private func kvRow(_ ns: KVNamespace) -> some View {
        // No raw namespace ID as the subtitle (it read as "k1" / a hex
        // string); the ID is copyable from the row's context menu.
        IconListRow(
            title: Text(verbatim: ns.title),
            systemImage: AppSymbol.key
        )
    }

    @ViewBuilder
    private func d1Row(_ db: D1Database) -> some View {
        IconListRow(
            title: Text(verbatim: db.name),
            subtitle: d1Subtitle(db),
            systemImage: AppSymbol.database
        ) {
            EmptyView()
        }
    }

    private func d1Subtitle(_ db: D1Database) -> Text? {
        // UUID is copyable from the context menu and shown in the console;
        // the row only needs the size.
        guard let size = db.fileSize else { return nil }
        return Text(verbatim: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
    }
}
