import SwiftUI

// MARK: - AddLoadBalancerView

// Apple HIG Compliant Cloudflare Load Balancer Wizard

struct AddLoadBalancerView: View {
    let zoneId: String
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""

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
            String(describing: selectedPools),
            String(describing: fallbackPool)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var enabled: Bool = true
    @State private var proxied: Bool = true
    @State private var ttl: String = "30"
    @State private var steeringPolicy: String = "off"
    @State private var sessionAffinity: String = "none"
    @State private var selectedPools: Set<String> = []
    @State private var fallbackPool: String = ""

    @State private var isSubmitting: Bool = false
    @State private var submitError: String?

    // LocalizedStringKey labels: a plain String tuple rendered the raw English ("Off", "None").
    let steeringOptions: [(LocalizedStringKey, String)] = [
        ("Off", "off"),
        ("Geo", "geo"),
        ("Random", "random"),
        ("Dynamic Latency", "dynamic_latency"),
        ("Proximity", "proximity")
    ]

    let affinityOptions: [(LocalizedStringKey, String)] = [
        ("No Affinity", "none"),
        ("Cookie", "cookie"),
        ("IP Cookie", "ip_cookie")
    ]

    var isValid: Bool {
        let host = name.trimmingCharacters(in: .whitespaces)
        if host.isEmpty || !host.contains(".") || host.contains(" ") || host.contains("/") { return false }
        if selectedPools.isEmpty { return false }
        if fallbackPool.isEmpty { return false }
        if !proxied {
            guard let ttlValue = Int(ttl), (30 ... 86_400).contains(ttlValue) else { return false }
        }
        return true
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let errorMessage = submitError, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }

                UnifiedCardSection(title: Text("Basic Details"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Hostname", icon: AppSymbol.domain, text: $name,
                            prompt: String(localized: "e.g. lb.example.com"), keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.done)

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
                            .submitLabel(.done)
                        }
                    }
                }, footer: {
                    FeatureFooter(
                        text: proxied
                            ? LocalizedStringKey("When proxied, DNS TTL is managed by Cloudflare.")
                            : LocalizedStringKey("TTL applies to DNS-only mode.")
                    )
                })
                UnifiedCardSection(title: "Traffic Steering") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Steering Policy", icon: AppSymbol.loadBalancer,
                            selection: steeringPolicy,
                            options: steeringOptions.map { FeatureOption(value: $0.1, title: $0.0) }
                        ) { steeringPolicy = $0 }
                            .unifiedCardRow()

                        UnifiedCardDivider()

                        DropdownMenuRow(
                            title: "Session Affinity", icon: AppSymbol.link,
                            selection: sessionAffinity,
                            options: affinityOptions.map { FeatureOption(value: $0.1, title: $0.0) }
                        ) { sessionAffinity = $0 }
                            .unifiedCardRow()
                    }
                }

                UnifiedCardSection(title: Text("Default Pools"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        if viewModel.pools.isEmpty {
                            InlineEmptyRow("No origin pools available in this account.")
                                .unifiedCardRow()
                        } else {
                            ForEach(Array(viewModel.pools.enumerated()), id: \.element.id) { index, pool in
                                if index > 0 {
                                    UnifiedCardDivider()
                                }
                                SelectionOptionRow(
                                    title: Text(verbatim: pool.name ?? pool.id),
                                    systemImage: AppSymbol.dnsRecords,
                                    isSelected: selectedPools.contains(pool.id)
                                ) {
                                    if selectedPools.contains(pool.id) {
                                        selectedPools.remove(pool.id)
                                    } else {
                                        selectedPools.insert(pool.id)
                                    }
                                }
                                .unifiedCardRow()
                            }
                        }
                    }
                }, footer: {
                    FeatureFooter(text: "Select pools to be used as default. Must have at least one.")
                })

                if !viewModel.pools.isEmpty {
                    UnifiedCardSection(title: Text("Fallback Pool"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            DropdownMenuRow(
                                title: "Fallback Pool", icon: AppSymbol.redirectTarget,
                                selection: fallbackPool,
                                options: [FeatureOption(value: "", title: "None Selected")]
                                    + viewModel.pools.map { FeatureOption(value: $0.id, verbatim: $0.name ?? $0.id) }
                            ) { fallbackPool = $0 }
                                .unifiedCardRow()
                        }
                    }, footer: {
                        FeatureFooter(text: "Traffic will be routed here if all default pools fail.")
                    })
                }
            }
            .keyboardDismissible()
            .navigationTitle("Create Load Balancer")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Save")
                                .fontWeight(DesignTokens.Weight.semibold)
                        }
                    }
                    .disabled(!isValid || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isSubmitting)
        }
    }

    private func save() {
        isSubmitting = true
        HapticManager.impact(.medium)

        // Preserve the pools' listed order as failover priority; a Set's
        // iteration order is arbitrary.
        let poolsArray = viewModel.pools.map(\.id).filter { selectedPools.contains($0) }

        let payload = LoadBalancerUpdate(
            name: name.trimmingCharacters(in: .whitespaces),
            enabled: enabled,
            ttl: proxied ? nil : Int(ttl),
            proxied: proxied,
            defaultPools: poolsArray,
            fallbackPool: fallbackPool,
            steeringPolicy: steeringPolicy,
            sessionAffinity: sessionAffinity
        )

        Task {
            let success = await viewModel.createLoadBalancer(payload: payload)
            isSubmitting = false
            if success {
                HapticManager.notification(.success)
                ToastManager.shared.showSuccess("Load Balancer Created")
                dismiss()
            } else {
                HapticManager.notification(.error)
                submitError = viewModel.errorMessage
            }
        }
    }
}
