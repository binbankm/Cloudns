import SwiftUI
import UniformTypeIdentifiers

// MARK: - DNSRecordsView

// Apple HIG Compliant DNS Record Management (iOS 16.0+)

struct DNSRecordsView: View {
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.themeOnAccent) private var themeOnAccent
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
            .listStyle(.plain)
            .tabBarBottomClearance()
            .scrollContentBackground(.hidden)
            .background(DesignTokens.Colors.page.ignoresSafeArea())
            .keyboardDismissible()
            .expandableSearch(
                text: $viewModel.searchQuery,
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
                if editMode?.wrappedValue.isEditing == true && !multiSelection.isEmpty {
                    ToolbarItem(placement: .bottomBar) {
                        bottomBar
                    }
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
                searchQuery: (viewModel.hasFetchedData && displayRecords.isEmpty && !viewModel.searchQuery.isEmpty
                    && !viewModel.canLoadMore) ? viewModel.searchQuery : nil,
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

            if viewModel.hasFetchedData && !viewModel.records.isEmpty {
                // Quota is context, not a search result: it leaves while
                // searching, but the type chips stay so the active filter
                // remains visible and changeable.
                if viewModel.searchQuery.isEmpty {
                    QuotaSection(usage: quota, tier: planStore.tier(for: zoneId))
                }
                Section {
                    typeFilterChips
                        .listRowInsets(EdgeInsets(
                            top: DesignTokens.Spacing.md, leading: DesignTokens.Spacing.page,
                            bottom: DesignTokens.Spacing.md, trailing: DesignTokens.Spacing.page
                        ))
                }
            }

            if displayRecords.isEmpty && !viewModel.records.isEmpty && viewModel.searchQuery.isEmpty {
                if viewModel.canLoadMore {
                    // The filter matches nothing on the loaded pages yet, but
                    // unloaded pages may hold matches: keep paging (the
                    // load-more row below only exists with visible records)
                    // instead of claiming no record matches.
                    Section {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .onAppear {
                                Task { await viewModel.fetchRecords() }
                            }
                    }
                } else {
                    // Filtered to nothing: say so instead of a blank list (records
                    // exist; the current filter is what hides them).
                    Section {
                        InlineEmptyRow("No records match the current filter.")
                        Button {
                            viewModel.resetFilters()
                            HapticManager.selection()
                        } label: {
                            IconListRow("Reset All Filters", systemImage: AppSymbol.reset)
                        }
                    }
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

    private var typeFilterChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: DesignTokens.Spacing.md) {
                filterChip(
                    // Server-side total, not the loaded page count.
                    title: Text("All") + Text(verbatim: " \(max(viewModel.totalCount, viewModel.records.count))"),
                    isSelected: viewModel.selectedType == "ALL"
                ) { viewModel.selectedType = "ALL" }
                ForEach(filterableTypes, id: \.self) { type in
                    filterChip(
                        // Per-type counts are exact only once every page is
                        // loaded; while paging they would understate.
                        title: viewModel.canLoadMore
                            ? Text(verbatim: type)
                            : Text(verbatim: "\(type) \(typeCounts[type] ?? 0)"),
                        isSelected: viewModel.selectedType == type
                    ) {
                        viewModel.selectedType = viewModel.selectedType == type ? "ALL" : type
                    }
                }
            }
            .padding(.vertical, DesignTokens.Spacing.xs)
        }
        .scrollIndicators(.hidden)
    }

    private func filterChip(title: Text, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.selection()
            action()
        } label: {
            title
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .padding(.vertical, DesignTokens.Spacing.md)
                .foregroundStyle(isSelected ? themeOnAccent : Color.primary)
                .background(isSelected ? themeAccent : Color(uiColor: .tertiarySystemFill))
                .clipShape(Capsule())
                // HIG minimum tap target without inflating the capsule.
                .frame(minHeight: DesignTokens.Touch.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var bottomBar: some View {
        if !multiSelection.isEmpty {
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

    @ViewBuilder
    private var recordsSections: some View {
        // One list in the chosen sort order. Grouping by type as well as
        // filtering by type (chips above) made the same dimension appear
        // three times on one page; the chips are the single type filter.
        Section {
            ForEach(displayRecords) { record in
                recordRow(record)
                    // Compact-list exception (user-approved): plain list with
                    // swipe actions and EditMode multi-select, spacing on the
                    // shared tokens. Denser than a card row (md, not lg):
                    // records are scanned, not read one by one.
                    .listRowInsets(EdgeInsets(
                        top: DesignTokens.Spacing.md, leading: DesignTokens.Spacing.page,
                        bottom: DesignTokens.Spacing.md, trailing: DesignTokens.Spacing.page
                    ))
            }
        }
    }

    @ViewBuilder
    private func recordRow(_ record: DNSRecord) -> some View {
        if editMode?.wrappedValue.isEditing == true {
            // Selecting for batch delete: display-only row (no proxy toggle,
            // context menu or swipe actions competing with selection taps).
            DNSRecordRowView(record: record, onToggleProxy: nil)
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
}

extension DNSRecordsView {
    // MARK: - Subviews

    /// Only types actually present (in the form's canonical order): offering
    /// 19 chips when the zone holds three types made most taps filter to an
    /// empty list. The selected type stays even if its last record vanished.
    private var filterableTypes: [String] {
        let known = ["A", "AAAA", "CNAME", "HTTPS", "SVCB", "TXT", "MX", "NS", "SRV", "CAA",
                     "PTR", "CERT", "DNSKEY", "DS", "NAPTR", "SMIMEA", "SSHFP", "TLSA", "URI"]
        let present = Set(viewModel.records.map { $0.type.uppercased() })
        var types = known.filter { present.contains($0) }
        types += present.subtracting(known).sorted()
        if viewModel.selectedType != "ALL", !types.contains(viewModel.selectedType) {
            types.append(viewModel.selectedType)
        }
        return types
    }

    private var typeCounts: [String: Int] {
        Dictionary(grouping: viewModel.records) { $0.type.uppercased() }.mapValues(\.count)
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
        HStack(spacing: DesignTokens.Spacing.md) {
            Menu {
                // Filter by proxy status (type filtering lives in the chips above the list)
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
                            Label("Proxied", systemImage: AppSymbol.select)
                        } else {
                            Text("Proxied")
                        }
                    }

                    Button {
                        viewModel.selectedProxyStatus = "DNS_ONLY"
                        HapticManager.selection()
                    } label: {
                        if viewModel.selectedProxyStatus == "DNS_ONLY" {
                            Label("DNS Only", systemImage: AppSymbol.select)
                        } else {
                            Text("DNS Only")
                        }
                    }
                } label: {
                    Label(
                        proxyFilterTitle,
                        systemImage: AppSymbol.cloud
                    )
                }

                // Sort records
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
                    withAnimation(DesignTokens.Motion.standard) {
                        editMode?.wrappedValue = (editMode?.wrappedValue.isEditing ?? false) ? .inactive : .active
                    }
                    if editMode?.wrappedValue.isEditing != true { multiSelection.removeAll() }
                } label: {
                    Label(
                        (editMode?.wrappedValue.isEditing ?? false) ? LocalizedStringKey("Done") : LocalizedStringKey("Select Records"),
                        systemImage: AppSymbol.edit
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
                    .disabled(quota.isFull)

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
                    .disabled(quota.isFull)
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
