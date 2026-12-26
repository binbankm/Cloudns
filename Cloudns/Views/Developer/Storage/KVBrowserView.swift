import SwiftUI

// MARK: - KVBrowserView

// Apple HIG Compliant Cloudflare Workers KV & D1 SQL Storage Hub

struct KVBrowserView: View {
    let accountId: String
    @StateObject private var viewModel: KVViewModel

    @State private var searchText = ""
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

    private var filteredNamespaces: [KVNamespace] {
        if searchText.isEmpty { return viewModel.namespaces }
        return viewModel.namespaces.filter {
            $0.title.localizedStandardContains(searchText) ||
                $0.id.localizedStandardContains(searchText)
        }
    }

    private var filteredDatabases: [D1Database] {
        if searchText.isEmpty { return viewModel.d1Databases }
        return viewModel.d1Databases.filter {
            $0.name.localizedStandardContains(searchText) ||
                $0.uuid.localizedStandardContains(searchText)
        }
    }

    /// Whether the list for the selected segment (0 = KV, 1 = D1) has no items at all.
    private var selectedSegmentIsEmpty: Bool {
        switch viewModel.selectedSegment {
        case 0: return viewModel.namespaces.isEmpty
        case 1: return viewModel.d1Databases.isEmpty
        default: return false
        }
    }

    private var filteredSegmentIsEmpty: Bool {
        switch viewModel.selectedSegment {
        case 0: return filteredNamespaces.isEmpty
        case 1: return filteredDatabases.isEmpty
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

        VStack(spacing: 0) {
            Picker("Storage", selection: $viewModel.selectedSegment) {
                Text(kvTitle).tag(0)
                Text(d1Title).tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, LayoutSpacing.page)
            .padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))
            .onChange(of: viewModel.selectedSegment) { _ in
                HapticManager.selection()
            }

            contentView
        }
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: viewModel.selectedSegment == 0 ? "Search KV Namespaces" : "Search D1 Databases"
        )
        .background(Color(.systemGroupedBackground))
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
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingCreateD1Sheet) {
            D1CreateDatabaseSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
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
        .refreshable {
            await viewModel.fetchData()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            FeatureHintSection(summary: "Global low-latency key-value & SQL")
            if viewModel.selectedSegment == 0 {
                if !filteredNamespaces.isEmpty {
                    Section {
                        ForEach(filteredNamespaces) { ns in
                            NavigationLink {
                                KVNamespaceKeysView(accountId: accountId, namespace: ns)
                            } label: {
                                kvRow(ns)
                            }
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    namespaceToDelete = ns
                                    showingDeleteKVAlert = true
                                }
                            }
                        }
                    }
                }
            } else {
                if !filteredDatabases.isEmpty {
                    Section {
                        ForEach(filteredDatabases) { db in
                            NavigationLink {
                                D1ConsoleView(accountId: accountId, database: db)
                            } label: {
                                d1Row(db)
                            }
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    databaseToDelete = db
                                    showingDeleteD1Alert = true
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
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
            isSearchEmpty: !searchText.isEmpty && filteredSegmentIsEmpty,
            searchQuery: searchText,
            errorMessage: selectedSegmentIsEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
    }

    @ViewBuilder
    private func kvRow(_ ns: KVNamespace) -> some View {
        IconListRow(
            title: Text(verbatim: ns.title),
            subtitle: Text(verbatim: ns.id),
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
            if let version = db.version {
                Text(verbatim: version.uppercased())
                    .capsuleBadge(.neutral)
            }
        }
    }

    private func d1Subtitle(_ db: D1Database) -> Text {
        guard let size = db.fileSize else { return Text(verbatim: db.uuid) }
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        return Text(verbatim: "\(db.uuid) · \(formatted)")
    }
}
