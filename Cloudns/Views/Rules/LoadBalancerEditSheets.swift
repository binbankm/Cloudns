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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: enabled),
            String(describing: proxied),
            String(describing: ttl),
            String(describing: steeringPolicy),
            String(describing: sessionAffinity),
            String(describing: defaultPools),
            String(describing: fallbackPool),
            String(describing: affinityHeaders),
            String(describing: requireAllHeaders),
            String(describing: regionPools)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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
            && (proxied || (Int(ttl).map { (30 ... 86_400).contains($0) } ?? false))
            && LoadBalancerEditPayload.isAffinityValid(affinity: sessionAffinity, headers: affinityHeaders.map(\.name))
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Basic Details") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Hostname", icon: AppSymbol.domain, text: $name,
                            prompt: String(localized: "e.g. lb.example.com"), keyboard: .URL, isTechnical: true
                        )
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "Enable", icon: AppSymbol.routing,
                            settingId: nil,
                            isOn: $enabled.wrappedValue
                        ) { $enabled.wrappedValue = $0 }
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "Proxy through Cloudflare", icon: AppSymbol.cloud,
                            settingId: nil,
                            isOn: $proxied.wrappedValue
                        ) { $proxied.wrappedValue = $0 }
                        if !proxied {
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "TTL (seconds)", icon: AppSymbol.clock, text: $ttl, prompt: "30",
                                keyboard: .numberPad, isTechnical: true
                            )
                        }
                    }
                }
                UnifiedCardSection(title: "Traffic Steering") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Steering Policy", icon: AppSymbol.loadBalancer,
                            selection: steeringPolicy,
                            options: Self.steeringOptions.map { FeatureOption(value: $0.1, title: $0.0) }
                        ) { steeringPolicy = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Session Affinity", icon: AppSymbol.link,
                            selection: sessionAffinity,
                            options: Self.affinityOptions.map { FeatureOption(value: $0.1, title: $0.0) }
                        ) { sessionAffinity = $0 }
                            .unifiedCardRow()
                    }
                }
                if sessionAffinity == "header" {
                    UnifiedCardSection(title: Text("Affinity Headers"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            ForEach($affinityHeaders) { $header in
                                if header.id != affinityHeaders.first?.id {
                                    UnifiedCardDivider()
                                }
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    LabeledFormField(
                                        title: "Header Name", icon: AppSymbol.headers, text: $header.name,
                                        prompt: String(localized: "e.g. x-session-id"), isTechnical: true
                                    )
                                    Button(role: .destructive) {
                                        affinityHeaders.removeAll { $0.id == header.id }
                                        if affinityHeaders.isEmpty { affinityHeaders = [LBHeaderDraft()] }
                                    } label: {
                                        Image(systemName: AppSymbol.remove)
                                            .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Remove Header")
                                }
                                .padding(.trailing, DesignTokens.Spacing.cardPadding)
                            }
                            UnifiedCardDivider()
                            FeatureButtonRow(
                                title: "Add Header", icon: AppSymbol.add,
                                trailing: { EmptyView() }
                            ) {
                                affinityHeaders.append(LBHeaderDraft())
                            }
                            UnifiedCardDivider()
                            FeatureToggleRow(
                                title: "Require All Headers", icon: AppSymbol.headers,
                                settingId: nil,
                                isOn: $requireAllHeaders.wrappedValue
                            ) { $requireAllHeaders.wrappedValue = $0 }
                        }
                    }, footer: {
                        FeatureFooter(
                            text: """
                            Requests with the same values for these headers go to the same origin. Only \
                            works when the load balancer is proxied.
                            """
                        )
                    })
                }
                UnifiedCardSection(title: Text("Default Pools"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach(Array(defaultPools.enumerated()), id: \.element) { index, poolId in
                            if index > 0 {
                                UnifiedCardDivider()
                            }
                            IconListRow(title: Text(verbatim: poolName(poolId)), systemImage: AppSymbol.dnsRecords)
                                .unifiedCardRow()
                                .contextMenu {
                                    if index > 0 {
                                        Button {
                                            defaultPools.move(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
                                        } label: {
                                            Label("Move Up", systemImage: AppSymbol.moveUp)
                                        }
                                    }
                                    if index < defaultPools.count - 1 {
                                        Button {
                                            defaultPools.move(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
                                        } label: {
                                            Label("Move Down", systemImage: AppSymbol.moveDown)
                                        }
                                    }
                                    Button(role: .destructive) {
                                        defaultPools.remove(at: index)
                                    } label: {
                                        Label("Remove Pool", systemImage: AppSymbol.delete)
                                    }
                                }
                                .accessibilityActions {
                                    if index > 0 {
                                        Button("Move Up") {
                                            defaultPools.move(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
                                        }
                                    }
                                    if index < defaultPools.count - 1 {
                                        Button("Move Down") {
                                            defaultPools.move(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
                                        }
                                    }
                                    Button("Remove Pool", role: .destructive) {
                                        defaultPools.remove(at: index)
                                    }
                                }
                        }
                        let unused = viewModel.pools.filter { !defaultPools.contains($0.id) }
                        if !unused.isEmpty {
                            if !defaultPools.isEmpty {
                                UnifiedCardDivider()
                            }
                            Menu {
                                ForEach(unused) { pool in
                                    Button(pool.name ?? pool.id) { defaultPools.append(pool.id) }
                                }
                            } label: {
                                FeatureRowLabel(title: "Add Pool", icon: AppSymbol.add)
                                    .unifiedCardRow()
                            }
                        }
                    }
                }, footer: {
                    FeatureFooter(text: "Pools are tried in this order. Long-press a pool to change failover priority.")
                })
                UnifiedCardSection(title: "Fallback Pool") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Fallback Pool", icon: AppSymbol.redirectTarget,
                            selection: fallbackPool,
                            options: [FeatureOption(value: "", title: "None Selected")]
                                + viewModel.pools.map { FeatureOption(value: $0.id, verbatim: $0.name ?? $0.id) }
                        ) { fallbackPool = $0 }
                            .unifiedCardRow()
                    }
                }
                regionPoolsSection
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .navigationTitle("Edit Load Balancer")
            .onAppear { viewModel.errorMessage = nil }
            .keyboardDismissible()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                saveToolbar(disabled: !isValid || isSaving, saving: isSaving,
                            cancel: { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } },
                            action: save)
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

    private func poolName(_ id: String) -> String {
        viewModel.pools.first { $0.id == id }?.name ?? id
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

extension EditLoadBalancerSheet {
    /// region_pools: per-region pool order, used by Geo steering. Regions not listed fall back to the default pools.
    @ViewBuilder private var regionPoolsSection: some View {
        let assigned = LBRegion.codes.filter { regionPools[$0.code] != nil }
        let unassigned = LBRegion.codes.filter { regionPools[$0.code] == nil }
        UnifiedCardSection(title: Text("Region Pools"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                ForEach(Array(assigned.enumerated()), id: \.element.code) { index, region in
                    if index > 0 {
                        UnifiedCardDivider()
                    }
                    NavigationLink {
                        LBRegionPoolsEditor(
                            title: region.name,
                            pools: Binding(get: { regionPools[region.code] ?? [] }, set: { regionPools[region.code] = $0 }),
                            allPools: viewModel.pools
                        )
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            LabeledContent {
                                Text(verbatim: (regionPools[region.code] ?? []).map(poolName).joined(separator: ", "))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .displayValue()
                            } label: {
                                FeatureRowLabel(title: LocalizedStringKey(region.name), icon: AppSymbol.location)
                            }
                            RowChevron()
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            regionPools.removeValue(forKey: region.code)
                        } label: {
                            Label("Remove Region", systemImage: AppSymbol.delete)
                        }
                    }
                    .accessibilityActions {
                        Button("Remove Region", role: .destructive) {
                            regionPools.removeValue(forKey: region.code)
                        }
                    }
                }
                if !unassigned.isEmpty, !viewModel.pools.isEmpty {
                    if !assigned.isEmpty {
                        UnifiedCardDivider()
                    }
                    Menu {
                        ForEach(unassigned, id: \.code) { region in
                            Button(LocalizedStringKey(region.name)) {
                                regionPools[region.code] = defaultPools.isEmpty ? [viewModel.pools[0].id] : defaultPools
                            }
                        }
                    } label: {
                        FeatureRowLabel(title: "Add Region", icon: AppSymbol.add)
                            .unifiedCardRow()
                    }
                }
            }
        }, footer: {
            FeatureFooter(text: "Used by Geo steering. Regions without pools use the default pools.")
        })
    }
}
