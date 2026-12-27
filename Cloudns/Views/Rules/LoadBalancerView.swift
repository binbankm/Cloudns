import SwiftUI

// MARK: - LoadBalancerView

// Apple HIG Compliant Cloudflare Global Load Balancers, Origin Server Pools & Health Monitors

struct LoadBalancerView: View {
    let zoneId: String

    @StateObject private var viewModel: LoadBalancerViewModel
    @State private var selectedTab = 0
    @State private var showingAddSheet = false
    @State private var lbToDelete: LoadBalancer?
    @State private var poolToDelete: LBPool?
    @State private var monitorToDelete: LBMonitor?
    @State private var showingDeleteDialog = false
    @State private var editTarget: LBEditTarget?

    init(zoneId: String) {
        self.zoneId = zoneId
        _viewModel = StateObject(wrappedValue: LoadBalancerViewModel(zoneId: zoneId))
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // Outside the list: the empty/error overlay must not trap tab switching.
            Picker("Section", selection: $selectedTab) {
                Text("Load Balancers").tag(0)
                Text("Pools").tag(1)
                Text("Monitors").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.grid)
            .background(DesignTokens.Colors.page)
            // Plan badge on the page itself (the entry row alone is not
            // enough), outside the list so the empty-state overlay of an
            // empty tab cannot cover it.
            UnifiedCardGroup {
                IconListRow(
                    title: Text("Plan"),
                    subtitle: Text("Distribute traffic across origins"),
                    systemImage: AppIcon.loadBalancing.symbol
                ) {
                    PlanBadge(feature: .loadBalancing, zoneId: zoneId)
                }
                .unifiedCardRow()
            }
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.bottom, DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.page)
            contentList
        }
        .navigationTitle("Load Balancing")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .disabled(looksNotSubscribed)
                .accessibilityLabel("Add Load Balancing Resource")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            Group {
                if selectedTab == 0 {
                    AddLoadBalancerView(zoneId: zoneId, viewModel: viewModel)
                } else if selectedTab == 1 {
                    AddLBPoolSheetView(viewModel: viewModel)
                } else {
                    AddLBMonitorSheetView(viewModel: viewModel)
                }
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $editTarget) { target in
            Group {
                switch target {
                case .loadBalancer(let lb): EditLoadBalancerSheet(lb: lb, viewModel: viewModel)
                case .pool(let pool): EditLBPoolSheet(pool: pool, viewModel: viewModel)
                case .monitor(let mon): EditLBMonitorSheet(monitor: mon, viewModel: viewModel)
                }
            }
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Resource",
            isPresented: $showingDeleteDialog,
            titleVisibility: .visible
        ) {
            if let lb = lbToDelete {
                let name = (lb.name?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Load Balancer")
                Button("Delete '\(name)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteLoadBalancer(id: lb.id) }) {
                            ToastManager.shared.showSuccess("Load Balancer Deleted")
                            HapticManager.notification(.success)
                        }
                        lbToDelete = nil
                    }
                }
            } else if let pool = poolToDelete {
                let name = (pool.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Pool")
                Button("Delete '\(name)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deletePool(poolId: pool.id) }) {
                            ToastManager.shared.showSuccess("Origin Pool Deleted")
                            HapticManager.notification(.success)
                        }
                        poolToDelete = nil
                    }
                }
            } else if let mon = monitorToDelete {
                let name = (mon.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Monitor")
                Button("Delete '\(name)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteMonitor(monitorId: mon.id) }) {
                            ToastManager.shared.showSuccess("Health Monitor Deleted")
                            HapticManager.notification(.success)
                        }
                        monitorToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                lbToDelete = nil
                poolToDelete = nil
                monitorToDelete = nil
            }
        } message: {
            if let lb = lbToDelete {
                let name = (lb.name?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Resource")
                Text("Are you sure you want to delete Load Balancer '\(name)'?")
            } else if let pool = poolToDelete {
                let name = (pool.name?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Resource")
                Text("Are you sure you want to delete Origin Pool '\(name)'?")
            } else if let mon = monitorToDelete {
                let name = (mon.description?.trimmingCharacters(in: .whitespacesAndNewlines))
                    .flatMap { s in s.isEmpty ? nil : s } ?? String(localized: "Resource")
                Text("Are you sure you want to delete Health Monitor '\(name)'?")
            }
        }
    }

    private var looksNotSubscribed: Bool {
        viewModel.loadBalancers.isEmpty && viewModel.pools.isEmpty && viewModel.monitors.isEmpty
            && LoadBalancingAvailability.looksNotSubscribed(viewModel.errorMessage)
    }

    @ViewBuilder
    private var notSubscribedSection: some View {
        UnifiedCardGroup {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                IconListRow(
                    title: Text("Load Balancing is a paid add-on and does not appear to be enabled for this account."),
                    systemImage: AppSymbol.billing
                )
                if let message = viewModel.errorMessage {
                    Text(verbatim: message)
                        .font(DesignTokens.Typography.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .iconColumnTextIndent()
                }
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                    if let docs = CloudflareUpgradeLinks.enableLoadBalancingDocs {
                        Link(destination: docs) {
                            Label("How to enable Load Balancing", systemImage: AppSymbol.documentation)
                                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                        }
                    }
                    CloudflareUpgradeLink()
                }
                .iconColumnTextIndent()
            }
            .unifiedCardRow()
        }
    }

    @ViewBuilder
    private var contentList: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchData() }) {
            if looksNotSubscribed {
                notSubscribedSection
            }

            if selectedTab == 0 {
                if !viewModel.loadBalancers.isEmpty {
                    UnifiedCardRows(items: viewModel.loadBalancers) { lb in
                        Button { editTarget = .loadBalancer(lb) } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                lbRow(lb)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                editTarget = .loadBalancer(lb)
                            } label: {
                                Label("Edit", systemImage: AppSymbol.edit)
                            }
                            Button {
                                Task { await viewModel.setLoadBalancerEnabled(lb, enabled: !(lb.enabled ?? true)) }
                            } label: {
                                Label((lb.enabled ?? true) ? LocalizedStringKey("Disable") : LocalizedStringKey("Enable"),
                                      systemImage: (lb.enabled ?? true) ? AppSymbol.pause : AppSymbol.resume)
                            }
                            if let name = lb.name {
                                Button {
                                    copyToClipboard(name, toast: "Hostname Copied")
                                } label: {
                                    Label("Copy Hostname", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                lbToDelete = lb
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Load Balancer", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityActions {
                            Button("Delete", role: .destructive) {
                                lbToDelete = lb
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            }
                        }
                    }
                }
            } else if selectedTab == 1 {
                if !viewModel.pools.isEmpty {
                    UnifiedCardRows(items: viewModel.pools) { pool in
                        Button { editTarget = .pool(pool) } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                poolRow(pool)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                editTarget = .pool(pool)
                            } label: {
                                Label("Edit", systemImage: AppSymbol.edit)
                            }
                            if let name = pool.name {
                                Button {
                                    copyToClipboard(name, toast: "Pool Name Copied")
                                } label: {
                                    Label("Copy Pool Name", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                poolToDelete = pool
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Pool", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityActions {
                            Button("Delete", role: .destructive) {
                                poolToDelete = pool
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            }
                        }
                    }
                }
            } else {
                if !viewModel.monitors.isEmpty {
                    UnifiedCardRows(items: viewModel.monitors) { mon in
                        Button { editTarget = .monitor(mon) } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                monRow(mon)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                editTarget = .monitor(mon)
                            } label: {
                                Label("Edit", systemImage: AppSymbol.edit)
                            }
                            if let desc = mon.description {
                                Button {
                                    copyToClipboard(desc, toast: "Monitor Description Copied")
                                } label: {
                                    Label("Copy Description", systemImage: AppSymbol.copy)
                                }
                            }

                            Divider()

                            Button(role: .destructive) {
                                monitorToDelete = mon
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Monitor", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityActions {
                            Button("Delete", role: .destructive) {
                                monitorToDelete = mon
                                showingDeleteDialog = true
                                HapticManager.impact(.medium)
                            }
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Load Balancers…",
            error: viewModel.loadBalancers.isEmpty && viewModel.pools.isEmpty
                && viewModel.monitors.isEmpty && !looksNotSubscribed ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && isCurrentTabEmpty && !looksNotSubscribed,
            empty: currentEmptyConfig,
            onRetry: {
                Task { await viewModel.fetchData() }
            }
        )
    }
}

extension LoadBalancerView {
    private var isCurrentTabEmpty: Bool {
        if selectedTab == 0 { return viewModel.loadBalancers.isEmpty }
        if selectedTab == 1 { return viewModel.pools.isEmpty }
        return viewModel.monitors.isEmpty
    }

    private var currentEmptyConfig: EmptyStateConfig {
        if selectedTab == 0 {
            return EmptyStateConfig(
                title: "No Load Balancers",
                systemImage: AppSymbol.routing,
                description: "Distribute your traffic across multiple server pools with automatic failover.",
                actionTitle: "Add Load Balancer",
                action: { showingAddSheet = true }
            )
        } else if selectedTab == 1 {
            return EmptyStateConfig(
                title: "No Origin Pools",
                systemImage: AppSymbol.dnsRecords,
                description: "Create origin pools to group backend servers together.",
                actionTitle: "Add Pool",
                action: { showingAddSheet = true }
            )
        } else {
            return EmptyStateConfig(
                title: "No Health Monitors",
                systemImage: AppSymbol.healthCheck,
                description: "Send automated HTTP/HTTPS health checks to your origin servers.",
                actionTitle: "Add Monitor",
                action: { showingAddSheet = true }
            )
        }
    }

    private func lbRow(_ lb: LoadBalancer) -> some View {
        IconListRow(
            title: Text(verbatim: lb.name ?? lb.id),
            subtitle: lb.fallbackPool.map { poolId in Text("Fallback: \(viewModel.pools.first { $0.id == poolId }?.name ?? poolId)") },
            systemImage: AppIcon.loadBalancing.symbol,
            isActive: lb.enabled == true
        ) {
            if let enabled = lb.enabled {
                Text(enabled ? LocalizedStringKey("Active") : LocalizedStringKey("Inactive"))
                    .capsuleBadge(enabled ? .success : .neutral)
            } else {
                Text("Unknown")
                    .capsuleBadge(.neutral)
            }
        }
    }

    private func poolRow(_ pool: LBPool) -> some View {
        // Description and origin names in one wrapping subtitle; capsules overflowed
        // when origin names were long.
        // Origin names duplicated the count badge and truncated the
        // description; the badge carries the count, edit shows the origins.
        var parts: [String] = []
        if let description = pool.description, !description.isEmpty { parts.append(description) }
        return IconListRow(
            title: Text(verbatim: pool.name ?? pool.id),
            subtitle: parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · ")),
            systemImage: AppSymbol.dnsRecords
        ) {
            Text("\(pool.origins?.count ?? 0) Origins")
                .capsuleBadge(.neutral)
        }
    }

    private func monRow(_ monitor: LBMonitor) -> some View {
        var subtitle = "\(monitor.method ?? "GET") \(monitor.path ?? "/")"
        if let codes = monitor.expectedCodes {
            subtitle += " · " + String(localized: "Expect: \(codes)")
        }
        return IconListRow(
            title: Text(verbatim: monitor.description ?? monitor.id),
            subtitle: Text(verbatim: subtitle),
            systemImage: AppSymbol.healthCheck
        ) {
            Text(verbatim: monitor.type?.uppercased() ?? "HTTP")
                .capsuleBadge(.accent)
        }
    }
}

// MARK: - AddLBPoolSheetView (Inlined & Cohesive)

struct AddLBPoolSheetView: View {
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var poolName = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: poolName),
            String(describing: description),
            String(describing: originName),
            String(describing: originAddress)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var description = ""
    @State private var originName = ""
    @State private var originAddress = ""
    @State private var isSaving = false
    @State private var submitError: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let errorMessage = submitError, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
                UnifiedCardSection(title: "Pool Details") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Pool Name", text: $poolName,
                            prompt: String(localized: "e.g. primary-cluster"),
                            keyboard: .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.next)
                        UnifiedCardDivider()
                        LabeledFormField(title: "Description", text: $description)
                            .submitLabel(.next)
                    }
                }

                UnifiedCardSection(title: "Initial Origin Server") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Origin Name", text: $originName,
                            prompt: String(localized: "e.g. srv-01"), keyboard: .asciiCapable, isTechnical: true
                        )
                        .submitLabel(.next)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "IP or Hostname", text: $originAddress,
                            prompt: String(localized: "e.g. 192.0.2.1"), keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.done)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("New Origin Pool")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let origin = LBOrigin(
                                id: nil,
                                name: originName.trimmingCharacters(in: .whitespacesAndNewlines),
                                address: originAddress.trimmingCharacters(in: .whitespacesAndNewlines),
                                enabled: true, weight: 1.0
                            )
                            let update = LBPoolUpdate(
                                name: poolName.trimmingCharacters(in: .whitespacesAndNewlines),
                                description: description.isEmpty ? nil : description,
                                enabled: true,
                                minimumOrigins: 1,
                                monitor: nil,
                                origins: [origin]
                            )
                            let success = await viewModel.createPool(payload: update)
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Origin Pool Created")
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                                submitError = viewModel.errorMessage
                            }
                            isSaving = false
                        }
                    }
                    .disabled(
                        !LBEditValidation.isValidPoolName(poolName)
                            || originName.trimmingCharacters(in: .whitespaces).isEmpty
                            || originAddress.trimmingCharacters(in: .whitespaces).isEmpty || isSaving
                    )
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSaving)
        }
    }
}
