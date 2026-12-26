import SwiftUI

// MARK: - LoadBalancerView

// Apple HIG Compliant Cloudflare Global Load Balancers, Origin Server Pools & Health Monitors

struct LoadBalancerView: View {
    @Environment(\.themeAccent) private var themeAccent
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
        contentList
            .navigationTitle("Load Balancing")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await viewModel.fetchData()
            }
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
            }
            .sheet(item: $editTarget) { target in
                switch target {
                case .loadBalancer(let lb): EditLoadBalancerSheet(lb: lb, viewModel: viewModel)
                case .pool(let pool): EditLBPoolSheet(pool: pool, viewModel: viewModel)
                case .monitor(let mon): EditLBMonitorSheet(monitor: mon, viewModel: viewModel)
                }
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
        Section {
            VStack(alignment: .leading, spacing: 8) {
                IconListRow(
                    title: Text("Load Balancing is a paid add-on and does not appear to be enabled for this account."),
                    systemImage: AppSymbol.billing
                )
                if let message = viewModel.errorMessage {
                    Text(verbatim: message)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if let docs = CloudflareUpgradeLinks.enableLoadBalancingDocs {
                        Link(destination: docs) {
                            Label("How to enable Load Balancing", systemImage: AppSymbol.documentation)
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    CloudflareUpgradeLink()
                }
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var contentList: some View {
        List {
            Section {
                Picker("Section", selection: $selectedTab) {
                    Text("Load Balancers").tag(0)
                    Text("Pools").tag(1)
                    Text("Monitors").tag(2)
                }
                .pickerStyle(.segmented)
            }

            if looksNotSubscribed {
                notSubscribedSection
            }

            if selectedTab == 0 {
                if !viewModel.loadBalancers.isEmpty {
                    Section("Load Balancers (\(viewModel.loadBalancers.count))") {
                        ForEach(viewModel.loadBalancers) { lb in
                            lbRow(lb)
                                .contentShape(Rectangle())
                                .onTapGesture { editTarget = .loadBalancer(lb) }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        editTarget = .loadBalancer(lb)
                                    } label: {
                                        Label("Edit", systemImage: AppSymbol.edit)
                                    }
                                    .tint(themeAccent)
                                }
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
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    ConfirmDeleteSwipeButton {
                                        lbToDelete = lb
                                        showingDeleteDialog = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                        }
                    }
                }
            } else if selectedTab == 1 {
                if !viewModel.pools.isEmpty {
                    Section("Origin Pools (\(viewModel.pools.count))") {
                        ForEach(viewModel.pools) { pool in
                            poolRow(pool)
                                .contentShape(Rectangle())
                                .onTapGesture { editTarget = .pool(pool) }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        editTarget = .pool(pool)
                                    } label: {
                                        Label("Edit", systemImage: AppSymbol.edit)
                                    }
                                    .tint(themeAccent)
                                }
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
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    ConfirmDeleteSwipeButton {
                                        poolToDelete = pool
                                        showingDeleteDialog = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                        }
                    }
                }
            } else {
                if !viewModel.monitors.isEmpty {
                    Section("Health Monitors (\(viewModel.monitors.count))") {
                        ForEach(viewModel.monitors) { mon in
                            monRow(mon)
                                .contentShape(Rectangle())
                                .onTapGesture { editTarget = .monitor(mon) }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        editTarget = .monitor(mon)
                                    } label: {
                                        Label("Edit", systemImage: AppSymbol.edit)
                                    }
                                    .tint(themeAccent)
                                }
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
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    ConfirmDeleteSwipeButton {
                                        monitorToDelete = mon
                                        showingDeleteDialog = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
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
                systemImage: AppSymbol.heartbeat,
                description: "Send automated HTTP/HTTPS health checks to your origin servers.",
                actionTitle: "Add Monitor",
                action: { showingAddSheet = true }
            )
        }
    }

    private func lbRow(_ lb: LoadBalancer) -> some View {
        IconListRow(
            title: Text(verbatim: lb.name ?? lb.id),
            subtitle: lb.fallbackPool.map { Text("Fallback: \($0)") },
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

    @ViewBuilder
    private func poolRow(_ pool: LBPool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            IconListRow(
                title: Text(verbatim: pool.name ?? pool.id),
                subtitle: pool.description.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) },
                systemImage: AppSymbol.dnsRecords
            ) {
                Text("\(pool.origins?.count ?? 0) Origins")
                    .capsuleBadge(.neutral)
            }
            if let origins = pool.origins, !origins.isEmpty {
                HStack(spacing: 6) {
                    ForEach(origins.prefix(3), id: \.idResolved) { o in
                        Text(verbatim: o.name ?? o.address ?? "-")
                            .capsuleBadge(.neutral)
                    }
                }
                .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
            }
        }
    }

    @ViewBuilder
    private func monRow(_ monitor: LBMonitor) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            IconListRow(
                title: Text(verbatim: monitor.description ?? monitor.id),
                systemImage: AppSymbol.heartbeat
            ) {
                Text(verbatim: monitor.type?.uppercased() ?? "HTTP")
                    .capsuleBadge(.accent)
            }
            HStack(spacing: 6) {
                Text(verbatim: monitor.method ?? "GET")
                    .font(.caption.weight(.semibold))
                Text(verbatim: monitor.path ?? "/")
                    .font(.caption.monospaced())
                Spacer()
                if let codes = monitor.expectedCodes {
                    Text("Expect: \(codes)")
                        .font(.caption2)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
    }
}

// MARK: - AddLBPoolSheetView (Inlined & Cohesive)

struct AddLBPoolSheetView: View {
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var poolName = ""
    @State private var description = ""
    @State private var originName = "origin-1"
    @State private var originAddress = "1.2.3.4"
    @State private var originWeight = 1.0
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Pool Details") {
                    LabeledFormField(
                        title: "Pool Name", text: $poolName,
                        prompt: String(localized: "e.g. primary-cluster"),
                        keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)
                    LabeledFormField(title: "Description (Optional)", text: $description)
                        .submitLabel(.next)
                }

                Section("Initial Origin Server") {
                    LabeledFormField(
                        title: "Origin Name", text: $originName,
                        prompt: String(localized: "e.g. srv-01"), keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)
                    LabeledFormField(
                        title: "IP or Hostname", text: $originAddress,
                        prompt: String(localized: "e.g. 192.0.2.1"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Origin Pool")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let origin = LBOrigin(id: nil, name: originName, address: originAddress, enabled: true, weight: originWeight)
                            let update = LBPoolUpdate(
                                name: poolName,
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
                            }
                            isSaving = false
                        }
                    }
                    .disabled(poolName.isEmpty || originAddress.isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }
}

// MARK: - AddLBMonitorSheetView (Inlined & Cohesive)

struct AddLBMonitorSheetView: View {
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var monitorType = "http"
    @State private var path = "/healthz"
    @State private var expectedCodes = "200"
    @State private var interval = 60
    @State private var timeout = 5
    @State private var retries = 2
    @State private var isSaving = false

    let monitorTypes = ["http", "https", "tcp", "udp_icmp", "icmp_ping"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Monitor Type") {
                    Picker("Type", selection: $monitorType) {
                        ForEach(monitorTypes, id: \.self) { t in
                            Text(verbatim: t.uppercased()).tag(t)
                        }
                    }
                    .selectableMenuValue()
                }

                Section("Health Check Request") {
                    LabeledFormField(
                        title: "Path", text: $path,
                        prompt: String(localized: "e.g. /healthz"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    LabeledFormField(
                        title: "Expected Status Code", text: $expectedCodes,
                        prompt: String(localized: "e.g. 200 or 2xx"),
                        keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.done)
                }

                Section("Check Timing") {
                    Stepper("Interval: \(interval)s", value: $interval, in: 10 ... 300, step: 10)
                        .selectableMenuValue()
                    Stepper("Timeout: \(timeout)s", value: $timeout, in: 1 ... 30)
                        .selectableMenuValue()
                    Stepper("Retries: \(retries)", value: $retries, in: 1 ... 5)
                        .selectableMenuValue()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Health Monitor")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let update = LBMonitorUpdate(
                                type: monitorType,
                                description: "\(monitorType.uppercased()) on \(path)",
                                method: "GET",
                                path: path,
                                port: nil,
                                retries: retries,
                                timeout: timeout,
                                interval: interval,
                                expectedCodes: expectedCodes
                            )
                            let success = await viewModel.createMonitor(payload: update)
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Health Monitor Created")
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(path.isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }
}
