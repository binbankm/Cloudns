import SwiftUI

// MARK: - Load Balancing edit sheets (Phase 3b)

// All edits use the documented PATCH endpoints so fields the app does not model
// (region/country pools, check regions, load shedding…) are left untouched.

enum LBEditTarget: Identifiable {
    case loadBalancer(LoadBalancer)
    case pool(LBPool)
    case monitor(LBMonitor)

    var id: String {
        switch self {
        case .loadBalancer(let lb): return "lb-\(lb.id)"
        case .pool(let pool): return "pool-\(pool.id)"
        case .monitor(let mon): return "mon-\(mon.id)"
        }
    }
}

// MARK: Load balancer

struct EditLoadBalancerSheet: View {
    let lb: LoadBalancer
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var enabled: Bool
    @State private var proxied: Bool
    @State private var ttl: String
    @State private var steeringPolicy: String
    @State private var sessionAffinity: String
    @State private var defaultPools: [String]
    @State private var fallbackPool: String
    @State private var affinityHeaders: [LBHeaderDraft]
    @State private var requireAllHeaders: Bool
    @State private var regionPools: [String: [String]]
    @State private var isSaving = false

    static let steeringOptions: [(LocalizedStringKey, String)] = [
        ("Off", "off"), ("Geo", "geo"), ("Random", "random"),
        ("Dynamic Latency", "dynamic_latency"), ("Proximity", "proximity"),
        ("Least Outstanding Requests", "least_outstanding_requests"),
        ("Least Connections", "least_connections")
    ]
    static let affinityOptions: [(LocalizedStringKey, String)] = [
        ("No Affinity", "none"), ("Cookie", "cookie"), ("IP Cookie", "ip_cookie"), ("Header", "header")
    ]

    init(lb: LoadBalancer, viewModel: LoadBalancerViewModel) {
        self.lb = lb
        self.viewModel = viewModel
        _name = State(initialValue: lb.name ?? "")
        _enabled = State(initialValue: lb.enabled ?? true)
        _proxied = State(initialValue: lb.proxied ?? false)
        _ttl = State(initialValue: lb.ttl.map(String.init) ?? "30")
        _steeringPolicy = State(initialValue: (lb.steeringPolicy ?? "").isEmpty ? "off" : (lb.steeringPolicy ?? "off"))
        _sessionAffinity = State(initialValue: lb.sessionAffinity ?? "none")
        _defaultPools = State(initialValue: lb.defaultPools ?? [])
        _fallbackPool = State(initialValue: lb.fallbackPool ?? "")
        let headers = lb.sessionAffinityAttributes?.headers ?? []
        _affinityHeaders = State(initialValue: (headers.isEmpty ? [""] : headers).map { LBHeaderDraft(name: $0) })
        _requireAllHeaders = State(initialValue: lb.sessionAffinityAttributes?.requireAllHeaders ?? false)
        _regionPools = State(initialValue: lb.regionPools ?? [:])
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !defaultPools.isEmpty && !fallbackPool.isEmpty
            && (proxied || Int(ttl) != nil)
            && LoadBalancerEditPayload.isAffinityValid(affinity: sessionAffinity, headers: affinityHeaders.map(\.name))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Basic Details") {
                    LabeledFormField(
                        title: "Hostname", icon: AppSymbol.domain, text: $name,
                        prompt: String(localized: "e.g. lb.example.com"), keyboard: .URL, isTechnical: true
                    )
                    FeatureToggleRow(
                        title: "Enable", icon: AppSymbol.routing,
                        settingId: nil,
                        isOn: $enabled.wrappedValue
                    ) { $enabled.wrappedValue = $0 }
                    FeatureToggleRow(
                        title: "Proxy through Cloudflare", icon: AppSymbol.cloud,
                        settingId: nil,
                        isOn: $proxied.wrappedValue
                    ) { $proxied.wrappedValue = $0 }
                    if !proxied {
                        LabeledFormField(
                            title: "TTL (seconds)", icon: AppSymbol.clock, text: $ttl, prompt: "30",
                            keyboard: .numberPad, isTechnical: true
                        )
                    }
                }
                Section("Traffic Steering") {
                    Picker(selection: $steeringPolicy) {
                        ForEach(Self.steeringOptions, id: \.1) { Text($0.0).tag($0.1) }
                    } label: {
                        FeatureRowLabel(title: "Steering Policy", icon: AppSymbol.routing)
                    }
                    .selectableMenuValue()
                    Picker(selection: $sessionAffinity) {
                        ForEach(Self.affinityOptions, id: \.1) { Text($0.0).tag($0.1) }
                    } label: {
                        FeatureRowLabel(title: "Session Affinity", icon: AppSymbol.link)
                    }
                    .selectableMenuValue()
                }
                if sessionAffinity == "header" {
                    Section(
                        header: Text("Affinity Headers"),
                        footer: FeatureFooter(
                            text: """
                            Requests with the same values for these headers go to the same origin. Only \
                            works when the load balancer is proxied.
                            """
                        )
                    ) {
                        ForEach($affinityHeaders) { $header in
                            LabeledFormField(
                                title: "Header Name", icon: AppSymbol.headers, text: $header.name,
                                prompt: String(localized: "e.g. x-session-id"), isTechnical: true
                            )
                        }
                        .onDelete { offsets in
                            affinityHeaders.remove(atOffsets: offsets)
                            if affinityHeaders.isEmpty { affinityHeaders = [LBHeaderDraft()] }
                        }
                        FeatureButtonRow(
                            title: "Add Header", icon: AppSymbol.add,
                            trailing: { EmptyView() }
                        ) {
                            affinityHeaders.append(LBHeaderDraft())
                        }
                        FeatureToggleRow(
                            title: "Require All Headers", icon: AppSymbol.headers,
                            settingId: nil,
                            isOn: $requireAllHeaders.wrappedValue
                        ) { $requireAllHeaders.wrappedValue = $0 }
                    }
                }
                Section(header: Text("Default Pools"), footer: FeatureFooter(text: "Pools are tried in this order. Drag to change failover priority.")) {
                    ForEach(defaultPools, id: \.self) { poolId in
                        IconListRow(title: Text(verbatim: poolName(poolId)), systemImage: AppSymbol.dnsRecords)
                    }
                    .onMove { defaultPools.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { defaultPools.remove(atOffsets: $0) }
                    let unused = viewModel.pools.filter { !defaultPools.contains($0.id) }
                    if !unused.isEmpty {
                        Menu {
                            ForEach(unused) { pool in
                                Button(pool.name ?? pool.id) { defaultPools.append(pool.id) }
                            }
                        } label: {
                            FeatureRowLabel(title: "Add Pool", icon: AppSymbol.add)
                        }
                    }
                }
                Section("Fallback Pool") {
                    Picker(selection: $fallbackPool) {
                        Text("None Selected").tag("")
                        ForEach(viewModel.pools) { pool in
                            Text(verbatim: pool.name ?? pool.id).tag(pool.id)
                        }
                    } label: {
                        FeatureRowLabel(title: "Select Fallback Pool", icon: AppSymbol.dnsRecords)
                    }
                    .selectableMenuValue()
                }
                regionPoolsSection
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit Load Balancer")
            .keyboardDismissible()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { saveToolbar(disabled: !isValid || isSaving, saving: isSaving, cancel: { dismiss() }, action: save) }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func poolName(_ id: String) -> String {
        viewModel.pools.first { $0.id == id }?.name ?? id
    }

    /// region_pools: per-region pool order, used by Geo steering. Regions not listed fall back to the default pools.
    @ViewBuilder private var regionPoolsSection: some View {
        let assigned = LBRegion.codes.filter { regionPools[$0.code] != nil }
        let unassigned = LBRegion.codes.filter { regionPools[$0.code] == nil }
        Section(header: Text("Region Pools"), footer: FeatureFooter(text: "Used by Geo steering. Regions without pools use the default pools.")) {
            ForEach(assigned, id: \.code) { region in
                NavigationLink {
                    LBRegionPoolsEditor(
                        title: region.name,
                        pools: Binding(get: { regionPools[region.code] ?? [] }, set: { regionPools[region.code] = $0 }),
                        allPools: viewModel.pools
                    )
                } label: {
                    LabeledContent {
                        Text(verbatim: (regionPools[region.code] ?? []).map(poolName).joined(separator: ", "))
                            .lineLimit(1)
                            .displayValue()
                    } label: {
                        FeatureRowLabel(title: LocalizedStringKey(region.name), icon: AppSymbol.location)
                    }
                }
            }
            .onDelete { offsets in
                for index in offsets { regionPools.removeValue(forKey: assigned[index].code) }
            }
            if !unassigned.isEmpty, !viewModel.pools.isEmpty {
                Menu {
                    ForEach(unassigned, id: \.code) { region in
                        Button(LocalizedStringKey(region.name)) {
                            regionPools[region.code] = defaultPools.isEmpty ? [viewModel.pools[0].id] : defaultPools
                        }
                    }
                } label: {
                    FeatureRowLabel(title: "Add Region", icon: AppSymbol.add)
                }
            }
        }
    }

    private func save() {
        isSaving = true
        let payload = LoadBalancerUpdate(
            name: name.trimmingCharacters(in: .whitespaces),
            enabled: enabled,
            ttl: proxied ? nil : Int(ttl),
            proxied: proxied,
            defaultPools: defaultPools,
            fallbackPool: fallbackPool,
            steeringPolicy: steeringPolicy,
            sessionAffinity: sessionAffinity,
            sessionAffinityAttributes: LoadBalancerEditPayload.attributes(
                original: lb.sessionAffinityAttributes,
                affinity: sessionAffinity,
                headers: affinityHeaders.map(\.name),
                requireAllHeaders: requireAllHeaders
            ),
            regionPools: LoadBalancerEditPayload.regionPools(
                regionPools,
                validPoolIds: viewModel.pools.isEmpty ? nil : Set(viewModel.pools.map(\.id))
            )
        )
        Task {
            let ok = await viewModel.updateLoadBalancer(id: lb.id, payload: payload)
            isSaving = false
            finish(ok, toast: "Load Balancer Updated", dismiss: dismiss)
        }
    }
}

// MARK: Pool

struct EditLBPoolSheet: View {
    let pool: LBPool
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var themeAccent

    @State private var name: String
    @State private var description: String
    @State private var enabled: Bool
    @State private var minimumOrigins: Int
    @State private var monitor: String
    @State private var origins: [LBOriginDraft]
    @State private var isSaving = false

    init(pool: LBPool, viewModel: LoadBalancerViewModel) {
        self.pool = pool
        self.viewModel = viewModel
        _name = State(initialValue: pool.name ?? "")
        _description = State(initialValue: pool.description ?? "")
        _enabled = State(initialValue: pool.enabled ?? true)
        _minimumOrigins = State(initialValue: pool.minOrigins ?? 1)
        _monitor = State(initialValue: pool.monitor ?? "")
        _origins = State(initialValue: (pool.origins ?? []).map(LBOriginDraft.init(origin:)))
    }

    private var builtOrigins: [LBOrigin] { LBEditValidation.origins(from: origins) }
    private var isValid: Bool { LBEditValidation.isValidPoolName(name) && !builtOrigins.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Pool Details"),
                        footer: FeatureFooter(text: "Only letters, numbers, hyphens and underscores are allowed in pool names.")) {
                    LabeledFormField(
                        title: "Pool Name", icon: AppSymbol.dnsRecords, text: $name,
                        prompt: String(localized: "e.g. primary-cluster"), isTechnical: true
                    )
                    LabeledFormField(title: "Description (Optional)", icon: AppSymbol.fileText, text: $description)
                    FeatureToggleRow(
                        title: "Enable", icon: AppSymbol.dnsRecords,
                        settingId: nil,
                        isOn: $enabled.wrappedValue
                    ) { $enabled.wrappedValue = $0 }
                    LBStepperRow(
                        title: "Minimum Healthy Origins", icon: AppSymbol.heartbeat,
                        valueText: "\(minimumOrigins)",
                        value: $minimumOrigins, range: 1 ... max(1, origins.count)
                    )
                    Picker(selection: $monitor) {
                        Text("No Monitor").tag("")
                        ForEach(viewModel.monitors) { mon in
                            Text(verbatim: mon.description?.isEmpty == false ? (mon.description ?? mon.id) : mon.id).tag(mon.id)
                        }
                    } label: {
                        FeatureRowLabel(title: "Health Monitor", icon: AppSymbol.heartbeat)
                    }
                    .selectableMenuValue()
                }
                Section(header: Text("Origins"), footer: FeatureFooter(text: "Weight ranges from 0 to 1. Rows without an address are ignored.")) {
                    ForEach($origins) { $origin in
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledFormField(
                                title: "Origin Name", icon: AppSymbol.dnsRecords, text: $origin.name,
                                prompt: String(localized: "e.g. srv-01"), isTechnical: true
                            )
                            LabeledFormField(
                                title: "IP or Hostname", icon: AppSymbol.domain, text: $origin.address,
                                prompt: String(localized: "e.g. 192.0.2.1"), keyboard: .URL, isTechnical: true
                            )
                            FeatureToggleRow(
                                title: "Enable", icon: AppSymbol.dnsRecords,
                                settingId: nil,
                                isOn: $origin.enabled.wrappedValue
                            ) { $origin.enabled.wrappedValue = $0 }
                            HStack(spacing: LayoutSpacing.iconText) {
                                FeatureRowLabel(title: "Weight", icon: AppSymbol.speed)
                                Slider(value: $origin.weight, in: 0 ... 1, step: 0.05)
                                    .selectableMenuValue()
                                Text(verbatim: String(format: "%.2f", origin.weight))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(themeAccent)
                                    .frame(width: 36, alignment: .trailing)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { origins.remove(atOffsets: $0) }
                    FeatureButtonRow(
                        title: "Add Origin", icon: AppSymbol.add,
                        trailing: { EmptyView() }
                    ) {
                        origins.append(LBOriginDraft())
                    }
                }
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .keyboardDismissible()
            .navigationTitle("Edit Origin Pool")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { saveToolbar(disabled: !isValid || isSaving, saving: isSaving, cancel: { dismiss() }, action: save) }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func save() {
        isSaving = true
        let built = builtOrigins
        let payload = LBPoolUpdate(
            name: name.trimmingCharacters(in: .whitespaces),
            description: description,
            enabled: enabled,
            minimumOrigins: min(minimumOrigins, max(1, built.count)),
            monitor: monitor.isEmpty ? nil : monitor,
            origins: built
        )
        Task {
            let ok = await viewModel.updatePool(poolId: pool.id, payload: payload)
            isSaving = false
            finish(ok, toast: "Origin Pool Updated", dismiss: dismiss)
        }
    }
}

// MARK: Monitor

struct EditLBMonitorSheet: View {
    let monitor: LBMonitor
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var type: String
    @State private var description: String
    @State private var method: String
    @State private var path: String
    @State private var port: String
    @State private var expectedCodes: String
    @State private var interval: Int
    @State private var timeout: Int
    @State private var retries: Int
    @State private var isSaving = false

    static let types = ["http", "https", "tcp", "udp_icmp", "icmp_ping", "smtp"]

    init(monitor: LBMonitor, viewModel: LoadBalancerViewModel) {
        self.monitor = monitor
        self.viewModel = viewModel
        _type = State(initialValue: monitor.type ?? "http")
        _description = State(initialValue: monitor.description ?? "")
        _method = State(initialValue: monitor.method ?? "GET")
        _path = State(initialValue: monitor.path ?? "/")
        _port = State(initialValue: monitor.port.map(String.init) ?? "")
        _expectedCodes = State(initialValue: monitor.expectedCodes ?? "200")
        _interval = State(initialValue: monitor.interval ?? 60)
        _timeout = State(initialValue: monitor.timeout ?? 5)
        _retries = State(initialValue: monitor.retries ?? 2)
    }

    private var isHTTP: Bool { LBEditValidation.isHTTPMonitor(type) }
    private var isValid: Bool {
        if LBEditValidation.monitorRequiresPort(type) && Int(port) == nil { return false }
        if isHTTP && path.isEmpty { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Monitor Type") {
                    Picker("Type", selection: $type) {
                        ForEach(Self.types, id: \.self) { Text(verbatim: $0.uppercased()).tag($0) }
                    }
                    .selectableMenuValue()
                    LabeledFormField(title: "Description (Optional)", text: $description)
                }
                Section(
                    header: Text("Health Check Request"),
                    footer: FeatureFooter(
                        text: LBEditValidation.monitorRequiresPort(type)
                            ? LocalizedStringKey("A port is required for TCP, UDP and SMTP checks.")
                            : LocalizedStringKey("Leave the port empty to use the protocol default.")
                    )
                ) {
                    if isHTTP {
                        Picker("Method", selection: $method) {
                            Text(verbatim: "GET").tag("GET")
                            Text(verbatim: "HEAD").tag("HEAD")
                        }
                        .selectableMenuValue()
                        LabeledFormField(
                            title: "Path", text: $path,
                            prompt: String(localized: "e.g. /healthz"), isTechnical: true
                        )
                        LabeledFormField(
                            title: "Expected Status Code", text: $expectedCodes,
                            prompt: String(localized: "e.g. 200 or 2xx"), isTechnical: true
                        )
                    }
                    LabeledFormField(
                        title: "Port", text: $port,
                        prompt: String(localized: "Default"), keyboard: .numberPad, isTechnical: true
                    )
                }
                Section("Check Timing") {
                    LBStepperRow(
                        title: "Interval", icon: AppSymbol.clock,
                        valueText: "\(interval)s", value: $interval, range: 10 ... 3600, step: 10
                    )
                    LBStepperRow(
                        title: "Timeout", icon: AppSymbol.timer,
                        valueText: "\(timeout)s", value: $timeout, range: 1 ... 30
                    )
                    LBStepperRow(
                        title: "Retries", icon: AppSymbol.refresh,
                        valueText: "\(retries)", value: $retries, range: 0 ... 5
                    )
                }
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .keyboardDismissible()
            .navigationTitle("Edit Health Monitor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { saveToolbar(disabled: !isValid || isSaving, saving: isSaving, cancel: { dismiss() }, action: save) }
            .interactiveDismissDisabled(isSaving)
            .savingOverlay(isPresented: isSaving)
        }
    }

    private func save() {
        isSaving = true
        let payload = LBMonitorUpdate(
            type: type,
            description: description,
            method: isHTTP ? method : (type == "tcp" ? "connection_established" : nil),
            path: isHTTP ? path : nil,
            port: Int(port),
            retries: retries,
            timeout: timeout,
            interval: interval,
            expectedCodes: isHTTP ? expectedCodes : nil
        )
        Task {
            let ok = await viewModel.updateMonitor(monitorId: monitor.id, payload: payload)
            isSaving = false
            finish(ok, toast: "Health Monitor Updated", dismiss: dismiss)
        }
    }
}

/// Timing stepper in the feature-row shape: icon + name left, theme-colored value and
/// the stepper right, so values line up instead of trailing each label at a different x.
struct LBStepperRow: View {
    let title: LocalizedStringKey
    let icon: String
    let valueText: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Text(verbatim: valueText)
                    .foregroundStyle(themeAccent)
                    .monospacedDigit()
                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
                    .selectableMenuValue()
            }
        } label: {
            FeatureRowLabel(title: title, icon: icon)
        }
    }
}

// MARK: - Shared helpers

@MainActor
private func finish(_ ok: Bool, toast: LocalizedStringKey, dismiss: DismissAction) {
    if ok {
        ToastManager.shared.showSuccess(toast)
        dismiss()
    } else {
        HapticManager.notification(.error)
    }
}

@MainActor @ToolbarContentBuilder
private func saveToolbar(disabled: Bool, saving: Bool, cancel: @escaping () -> Void, action: @escaping () -> Void) -> some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
        Button("Cancel", action: cancel).disabled(saving)
    }
    ToolbarItem(placement: .confirmationAction) {
        Button(action: action) {
            if saving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
        }
        .disabled(disabled)
    }
}

// MARK: Region pools

struct LBHeaderDraft: Identifiable, Equatable {
    let id = UUID()
    var name = ""
}

private struct LBRegionPoolsEditor: View {
    let title: String
    @Binding var pools: [String]
    let allPools: [LBPool]

    var body: some View {
        Form {
            Section(footer: FeatureFooter(text: "Pools are tried in this order. Drag to change failover priority.")) {
                ForEach(pools, id: \.self) { poolId in
                    IconListRow(
                        title: Text(verbatim: allPools.first { $0.id == poolId }?.name ?? poolId),
                        systemImage: AppSymbol.dnsRecords
                    )
                }
                .onMove { pools.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { pools.remove(atOffsets: $0) }
                let unused = allPools.filter { !pools.contains($0.id) }
                if !unused.isEmpty {
                    Menu {
                        ForEach(unused) { pool in
                            Button(pool.name ?? pool.id) { pools.append(pool.id) }
                        }
                    } label: {
                        FeatureRowLabel(title: "Add Pool", icon: AppSymbol.add)
                    }
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(LocalizedStringKey(title))
        .navigationBarTitleDisplayMode(.inline)
    }
}
