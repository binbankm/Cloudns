import SwiftUI

// MARK: - AddLoadBalancerView

// Apple HIG Compliant Cloudflare Load Balancer Wizard

struct AddLoadBalancerView: View {
    let zoneId: String
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var enabled: Bool = true
    @State private var proxied: Bool = true
    @State private var ttl: String = "30"
    @State private var steeringPolicy: String = "off"
    @State private var sessionAffinity: String = "none"
    @State private var selectedPools: Set<String> = []
    @State private var fallbackPool: String = ""

    @State private var isSubmitting: Bool = false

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
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if selectedPools.isEmpty { return false }
        if fallbackPool.isEmpty { return false }
        if !proxied && Int(ttl) == nil { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                FeatureHintSection(
                    summary: "Cloudflare Load Balancing is a paid add-on service. Make sure it is active on your Cloudflare account."
                )

                Section(
                    header: Text("Basic Details"),
                    footer: FeatureFooter(
                        text: proxied
                            ? LocalizedStringKey("When proxied, DNS TTL is managed by Cloudflare.")
                            : LocalizedStringKey("TTL applies to DNS-only mode.")
                    )
                ) {
                    LabeledFormField(
                        title: "Hostname", icon: AppSymbol.domain, text: $name,
                        prompt: String(localized: "e.g. lb.example.com"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)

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
                        .submitLabel(.done)
                    }
                }
                Section("Traffic Steering") {
                    Picker(selection: $steeringPolicy) {
                        ForEach(steeringOptions, id: \.1) { option in
                            Text(option.0).tag(option.1)
                        }
                    } label: {
                        FeatureRowLabel(title: "Steering Policy", icon: AppSymbol.routing)
                    }
                    .selectableMenuValue()

                    Picker(selection: $sessionAffinity) {
                        ForEach(affinityOptions, id: \.1) { option in
                            Text(option.0).tag(option.1)
                        }
                    } label: {
                        FeatureRowLabel(title: "Session Affinity", icon: AppSymbol.link)
                    }
                    .selectableMenuValue()
                }

                Section(header: Text("Default Pools"), footer: FeatureFooter(text: "Select pools to be used as default. Must have at least one.")) {
                    if viewModel.pools.isEmpty {
                        InlineEmptyRow("No origin pools available in this account.")
                    } else {
                        ForEach(viewModel.pools) { pool in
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
                        }
                    }
                }

                if !viewModel.pools.isEmpty {
                    Section(header: Text("Fallback Pool"), footer: FeatureFooter(text: "Traffic will be routed here if all default pools fail.")) {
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
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Create Load Balancer")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!isValid || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
        }
    }

    private func save() {
        isSubmitting = true
        HapticManager.impact(.medium)

        let poolsArray = Array(selectedPools)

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
            }
        }
    }
}
