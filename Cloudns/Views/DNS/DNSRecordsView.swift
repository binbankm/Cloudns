import SwiftUI
import UniformTypeIdentifiers

// MARK: - DNSRecordsView

// Apple HIG Compliant DNS Record Management (iOS 16.0+)

struct DNSRecordsView: View {
    @Environment(\.themeAccent) private var themeAccent
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel: DNSRecordsViewModel
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingForm = false
    @State private var recordToEdit: DNSRecord?

    // Export / Import / Presets states
    @State private var showingExportSheet = false
    @State private var showingImporter = false
    @State private var showingPresetsSheet = false
    @State private var multiSelection = Set<String>()
    @State private var recordToDelete: DNSRecord?
    @State private var showingSingleDeleteDialog = false
    @State private var showingBatchDeleteDialog = false

    @Environment(\.editMode) private var editMode

    init(zoneId: String, zoneName: String) {
        self.zoneId = zoneId
        self.zoneName = zoneName
        _viewModel = StateObject(wrappedValue: DNSRecordsViewModel(zoneId: zoneId))
    }

    /// DNS record quota: Free 1,000 (zones created before 2024-09-01) or 200, Pro/Business 3,500,
    /// Enterprise account-based (unknown here). Uses the server-side total count.
    private var quota: QuotaUsage {
        let tier = planStore.tier(for: zoneId)
        let created = planStore.zone(for: zoneId)?.createdOn
        return QuotaUsage(used: viewModel.totalCount, limit: CloudflareFeatureCatalog.dnsRecordQuota(tier: tier, zoneCreatedOn: created))
    }

    var displayRecords: [DNSRecord] {
        viewModel.filteredRecords
    }

    var body: some View {
        recordsList
            .listStyle(.insetGrouped)
            .compactListTopMargin()
            .scrollDismissesKeyboard(.interactively)
            .searchable(
                text: $viewModel.searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search Records"
            )
            .navigationTitle("DNS Records")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.fetchRecords(isRefresh: true)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    trailingToolbar
                }
                ToolbarItem(placement: .bottomBar) {
                    bottomBar
                }
            }
            .modifier(DNSRecordsSheetsModifier(
                zoneName: zoneName,
                zoneId: zoneId,
                showingExportSheet: $showingExportSheet,
                showingPresetsSheet: $showingPresetsSheet,
                showingImporter: $showingImporter,
                showingForm: $showingForm,
                recordToEdit: $recordToEdit,
                viewModel: viewModel
            ))
            .modifier(DNSRecordsDialogsModifier(
                showingSingleDeleteDialog: $showingSingleDeleteDialog,
                showingBatchDeleteDialog: $showingBatchDeleteDialog,
                recordToDelete: $recordToDelete,
                multiSelection: $multiSelection,
                editMode: editMode,
                viewModel: viewModel
            ))
            .listState(
                isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
                loadingMessage: "Loading DNS Records…",
                error: viewModel.records.isEmpty ? viewModel.errorMessage : nil,
                isEmpty: viewModel.hasFetchedData && viewModel.records.isEmpty,
                empty: .init(
                    title: "No DNS Records",
                    systemImage: AppSymbol.dnsRecords,
                    description: "No DNS records found in this zone. Add A, CNAME, or MX records to start routing traffic.",
                    actionTitle: "Add Record",
                    action: { showingForm = true }
                ),
                searchQuery: (viewModel.hasFetchedData && displayRecords.isEmpty && !viewModel.searchQuery.isEmpty) ? viewModel.searchQuery : nil,
                onRetry: { Task { await viewModel.fetchRecords(isRefresh: true) } }
            )
            .task {
                await planStore.ensureLoaded(zoneId: zoneId)
                if !viewModel.hasFetchedData {
                    await viewModel.fetchRecords()
                }
            }
    }

    @ViewBuilder
    private var recordsList: some View {
        List(selection: $multiSelection) {
            PlanRestrictionSection(message: viewModel.errorMessage)

            if viewModel.hasFetchedData && !viewModel.records.isEmpty && viewModel.searchQuery.isEmpty {
                QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
            }

            if displayRecords.isEmpty && !viewModel.records.isEmpty && viewModel.searchQuery.isEmpty {
                // Filtered to nothing: say so instead of a blank list.
                Section {
                    InlineEmptyRow("No DNS Records")
                }
            }

            if !displayRecords.isEmpty {
                recordsSections

                if viewModel.canLoadMore && viewModel.hasFetchedData {
                    ProgressView()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                        .onAppear {
                            Task {
                                await viewModel.fetchRecords()
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        let isEditing = editMode?.wrappedValue.isEditing ?? false
        if isEditing && !multiSelection.isEmpty {
            let selectedCount = multiSelection.count
            Button(role: .destructive) {
                HapticManager.impact(.medium)
                showingBatchDeleteDialog = true
            } label: {
                Text("Delete Selected (\(selectedCount))")
                    .foregroundStyle(StatusTone.error.textColor)
            }
            .tint(StatusTone.error.color)
        }
    }

    private var groupedRecordTypes: [String] {
        Array(Set(displayRecords.map(\.type))).sorted()
    }

    private func records(for type: String) -> [DNSRecord] {
        displayRecords.filter { $0.type == type }
    }

    @ViewBuilder
    private var recordsSections: some View {
        if viewModel.searchQuery.isEmpty {
            ForEach(groupedRecordTypes, id: \.self) { type in
                let items = records(for: type)
                Section(header: Text("\(type) Records (\(items.count))")) {
                    ForEach(items) { record in
                        recordRow(record)
                    }
                }
            }
        } else {
            Section(header: Text("Matching Records (\(displayRecords.count))")) {
                ForEach(displayRecords) { record in
                    recordRow(record)
                }
            }
        }
    }

    @ViewBuilder
    private func recordRow(_ record: DNSRecord) -> some View {
        Group {
            if editMode?.wrappedValue.isEditing == true {
                DNSRecordRowView(
                    record: record,
                    onToggleProxy: {
                        Task { await viewModel.toggleProxy(for: record) }
                    }
                )
                .tag(record.id)
            } else {
                Button {
                    recordToEdit = record
                } label: {
                    DNSRecordRowView(
                        record: record,
                        onToggleProxy: {
                            Task { await viewModel.toggleProxy(for: record) }
                        }
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dns-record-\(record.id)")
            }
        }
        .contextMenu {
            Button {
                copyToClipboard(record.content ?? record.name, toast: "Record Content Copied")
            } label: {
                Label("Copy Content", systemImage: AppSymbol.copy)
            }

            Button {
                copyToClipboard(record.name, toast: "Record Name Copied")
            } label: {
                Label("Copy Name", systemImage: AppSymbol.copy)
            }

            if record.proxiable == true {
                Button {
                    Task { await viewModel.toggleProxy(for: record) }
                } label: {
                    Label(
                        record.proxied == true ? LocalizedStringKey("Switch to DNS Only") : LocalizedStringKey("Enable Cloudflare Proxy"),
                        systemImage: record.proxied == true ? AppSymbol.dnsOnly : AppSymbol.cloud
                    )
                }
            }

            Button {
                recordToEdit = record
            } label: {
                Label("Edit Record", systemImage: AppSymbol.edit)
            }

            Divider()

            Button(role: .destructive) {
                recordToDelete = record
                showingSingleDeleteDialog = true
            } label: {
                Label("Delete Record", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            ConfirmDeleteSwipeButton {
                recordToDelete = record
                showingSingleDeleteDialog = true
            }

            Button {
                recordToEdit = record
            } label: {
                Label("Edit", systemImage: AppSymbol.edit)
            }
            .tint(themeAccent)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                copyToClipboard(record.content ?? record.name, toast: "Record Content Copied")
            } label: {
                Label("Copy", systemImage: AppSymbol.copy)
            }
            .tint(themeAccent)
        }
    }
}

extension DNSRecordsView {
    // MARK: - Subviews

    /// Every record type the form can create, plus any other type already in the zone.
    private var filterableTypes: [String] {
        let known = ["A", "AAAA", "CNAME", "HTTPS", "SVCB", "TXT", "MX", "NS", "SRV", "CAA",
                     "PTR", "CERT", "DNSKEY", "DS", "NAPTR", "SMIMEA", "SSHFP", "TLSA", "URI"]
        return known + Set(viewModel.records.map(\.type)).subtracting(known).sorted()
    }

    private var proxyFilterTitle: LocalizedStringKey {
        switch viewModel.selectedProxyStatus {
        case "ALL": return "Proxy Status"
        case "PROXIED": return "Proxy: Proxied"
        default: return "Proxy: DNS Only"
        }
    }

    @ViewBuilder
    private var trailingToolbar: some View {
        HStack(spacing: 8) {
            Menu {
                // SubMenu 1: Filter by Type
                Menu {
                    Button {
                        viewModel.selectedType = "ALL"
                        HapticManager.selection()
                    } label: {
                        if viewModel.selectedType == "ALL" {
                            Label("All Types", systemImage: AppSymbol.select)
                        } else {
                            Text("All Types")
                        }
                    }

                    Divider()

                    ForEach(filterableTypes, id: \.self) { type in
                        Button {
                            viewModel.selectedType = type
                            HapticManager.selection()
                        } label: {
                            if viewModel.selectedType == type {
                                Label {
                                    Text(verbatim: type)
                                } icon: {
                                    Image(systemName: AppSymbol.select)
                                }
                            } else {
                                Text(verbatim: type)
                            }
                        }
                    }
                } label: {
                    Label(
                        viewModel.selectedType == "ALL" ? LocalizedStringKey("Record Type") : LocalizedStringKey("Type: \(viewModel.selectedType)"),
                        systemImage: AppSymbol.filter
                    )
                }

                // SubMenu 2: Filter by Proxy Status
                Menu {
                    Button {
                        viewModel.selectedProxyStatus = "ALL"
                        HapticManager.selection()
                    } label: {
                        if viewModel.selectedProxyStatus == "ALL" {
                            Label("All Statuses", systemImage: AppSymbol.select)
                        } else {
                            Text("All Statuses")
                        }
                    }

                    Button {
                        viewModel.selectedProxyStatus = "PROXIED"
                        HapticManager.selection()
                    } label: {
                        if viewModel.selectedProxyStatus == "PROXIED" {
                            Label("Proxied (Orange Cloud)", systemImage: AppSymbol.select)
                        } else {
                            Text("Proxied (Orange Cloud)")
                        }
                    }

                    Button {
                        viewModel.selectedProxyStatus = "DNS_ONLY"
                        HapticManager.selection()
                    } label: {
                        if viewModel.selectedProxyStatus == "DNS_ONLY" {
                            Label("DNS Only (Grey Cloud)", systemImage: AppSymbol.select)
                        } else {
                            Text("DNS Only (Grey Cloud)")
                        }
                    }
                } label: {
                    Label(
                        proxyFilterTitle,
                        systemImage: AppSymbol.cloud
                    )
                }

                // SubMenu 3: Sort Records
                Menu {
                    Button {
                        viewModel.sortOption = "name"
                        HapticManager.selection()
                    } label: {
                        if viewModel.sortOption == "name" {
                            Label("Name (A to Z)", systemImage: AppSymbol.select)
                        } else {
                            Text("Name (A to Z)")
                        }
                    }

                    Button {
                        viewModel.sortOption = "type"
                        HapticManager.selection()
                    } label: {
                        if viewModel.sortOption == "type" {
                            Label("Record Type", systemImage: AppSymbol.select)
                        } else {
                            Text("Record Type")
                        }
                    }
                } label: {
                    Label("Sort Records", systemImage: AppSymbol.upDown)
                }

                if viewModel.isFiltered {
                    Divider()

                    Button(role: .destructive) {
                        viewModel.resetFilters()
                        HapticManager.impact(.light)
                    } label: {
                        Label("Reset All Filters", systemImage: AppSymbol.reset)
                    }
                    .tint(StatusTone.error.color)
                }

                Divider()

                // Multi-select for batch delete (the list's edit mode had no entry point).
                Button {
                    withAnimation {
                        editMode?.wrappedValue = (editMode?.wrappedValue.isEditing ?? false) ? .inactive : .active
                    }
                    if editMode?.wrappedValue.isEditing != true { multiSelection.removeAll() }
                } label: {
                    Label(
                        (editMode?.wrappedValue.isEditing ?? false) ? LocalizedStringKey("Done") : LocalizedStringKey("Edit"),
                        systemImage: AppSymbol.select
                    )
                }

                Divider()

                // Tools & Presets Section
                Section("Tools") {
                    Button {
                        showingPresetsSheet = true
                    } label: {
                        Label("DNS Presets", systemImage: AppSymbol.presets)
                    }

                    Button {
                        showingExportSheet = true
                    } label: {
                        Label("Export BIND Zone File", systemImage: AppSymbol.share)
                    }

                    Button {
                        showingImporter = true
                    } label: {
                        Label("Import BIND Zone File", systemImage: AppSymbol.importFile)
                    }
                }
            } label: {
                Image(systemName: viewModel.isFiltered ? AppSymbol.filterActive : AppSymbol.more)
            }
            .accessibilityLabel(viewModel.isFiltered ? Text("DNS Options (Filtered)") : Text("DNS Options and Filters"))

            Button {
                showingForm = true
            } label: {
                Image(systemName: AppSymbol.add)
            }
            .disabled(quota.isFull)
            .accessibilityLabel("Add DNS Record")
            .accessibilityIdentifier("dns-add")
            .keyboardShortcut("n", modifiers: .command)
        }
    }
}
