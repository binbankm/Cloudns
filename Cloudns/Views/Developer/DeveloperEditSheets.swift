import SwiftUI

// MARK: - Hyperdrive & AI Gateway editors (Phase 3b)

struct HyperdriveEditSheet: View {
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject var viewModel: HyperdriveViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HyperdriveEditDraft
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(config: HyperdriveConfig, viewModel: HyperdriveViewModel) {
        self.viewModel = viewModel
        _draft = State(initialValue: HyperdriveEditDraft(config: config))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Config Name", text: $draft.name, isTechnical: true)
                }
                Section(
                    header: Text("Origin Database"),
                    footer: FeatureFooter(
                        text: "Leave the password empty to keep the current one. Cloudflare never returns stored passwords."
                    )
                ) {
                    LabeledFormField(
                        title: "Host", text: $draft.host,
                        prompt: "db.example.com", keyboard: .URL, isTechnical: true
                    )
                    LabeledFormField(
                        title: "Port", text: $draft.port,
                        prompt: "5432", keyboard: .numberPad, isTechnical: true
                    )
                    LabeledFormField(title: "Database Name", text: $draft.database, prompt: "app", isTechnical: true)
                    LabeledFormField(title: "User", text: $draft.user, prompt: "app_user", isTechnical: true)
                    LabeledFormField(
                        title: "New Password (optional)", text: $draft.newPassword,
                        isTechnical: true, isSecure: true
                    )
                }
                Section("Query Caching") {
                    FeatureToggleRow(
                        title: "Disable Caching", icon: AppSymbol.cache,
                        settingId: nil, isOn: draft.cachingDisabled
                    ) {
                        draft.cachingDisabled = $0
                    }
                    if !draft.cachingDisabled {
                        Stepper(value: $draft.maxAge, in: 1 ... 3600, step: 15) {
                            LabeledContent {
                                Text(verbatim: "\(draft.maxAge)s")
                                    .foregroundStyle(themeAccent)
                                    .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Max Age", icon: AppSymbol.clock)
                            }
                        }
                        .tint(themeAccent)
                        Stepper(value: $draft.staleWhileRevalidate, in: 0 ... 3600, step: 5) {
                            LabeledContent {
                                Text(verbatim: "\(draft.staleWhileRevalidate)s")
                                    .foregroundStyle(themeAccent)
                                    .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Stale While Revalidate", icon: AppSymbol.history)
                            }
                        }
                        .tint(themeAccent)
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Hyperdrive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!draft.isValid || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }

    private func save() {
        let body = draft.payload()
        guard body.objectValue?.isEmpty == false else {
            dismiss()
            return
        }
        isSaving = true
        errorMessage = nil
        Task {
            do {
                try await viewModel.updateConfig(id: draft.original.id, body: body)
                ToastManager.shared.showSuccess("Hyperdrive Updated")
                dismiss()
            } catch {
                HapticManager.notification(.error)
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

struct AIGatewayEditSheet: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    let gatewayId: String
    /// Called after a successful save so the presenting screen can reload what Cloudflare stored.
    var onSaved: (() async -> Void)?
    /// Receives the gateway as Cloudflare stored it after the save (from the PUT response).
    var onUpdated: ((AIGateway) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AIGatewayEditDraft()
    @State private var loaded = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !loaded {
                    Section { ToolLoadingRow(message: "Loading…") }
                } else {
                    Section(
                        header: Text("Logging"),
                        footer: FeatureFooter(
                            text: "Other settings (DLP, guardrails, spend limits…) are kept unchanged."
                        )
                    ) {
                        FeatureToggleRow(
                            title: "Collect Logs", icon: AppSymbol.auditLogs,
                            settingId: nil, isOn: draft.collectLogs
                        ) {
                            draft.collectLogs = $0
                        }
                    }
                    Section(
                        header: Text("Caching"),
                        footer: FeatureFooter(
                            text: "Set the TTL to 0 to turn caching off."
                        )
                    ) {
                        Stepper(value: $draft.cacheTTL, in: 0 ... 2_592_000, step: 60) {
                            LabeledContent {
                                Text(verbatim: "\(draft.cacheTTL)s")
                                    .foregroundStyle(themeAccent)
                                    .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Cache TTL", icon: AppSymbol.clock)
                            }
                        }
                        .tint(themeAccent)
                        FeatureToggleRow(
                            title: "Invalidate cache on update", icon: AppSymbol.refresh,
                            settingId: nil, isOn: draft.cacheInvalidateOnUpdate
                        ) {
                            draft.cacheInvalidateOnUpdate = $0
                        }
                    }
                    Section(
                        header: Text("Rate Limiting"),
                        footer: FeatureFooter(
                            text: "Set the limit to 0 to turn rate limiting off."
                        )
                    ) {
                        Stepper(value: $draft.rateLimit, in: 0 ... 1_000_000, step: 10) {
                            LabeledContent {
                                Text(verbatim: "\(draft.rateLimit)")
                                    .foregroundStyle(themeAccent)
                                    .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Requests", icon: AppSymbol.requests)
                            }
                        }
                        .tint(themeAccent)
                        Stepper(value: $draft.rateInterval, in: 0 ... 86_400, step: 10) {
                            LabeledContent {
                                Text(verbatim: "\(draft.rateInterval)s")
                                    .foregroundStyle(themeAccent)
                                    .monospacedDigit()
                            } label: {
                                FeatureRowLabel(title: "Interval", icon: AppSymbol.timer)
                            }
                        }
                        .tint(themeAccent)
                        Picker(selection: $draft.rateTechnique) {
                            Text("Fixed Window").tag("fixed")
                            Text("Sliding Window").tag("sliding")
                        } label: {
                            FeatureRowLabel(title: "Technique", icon: AppSymbol.rateLimit)
                        }
                        .selectableMenuValue()
                    }
                    Section(footer: FeatureFooter(text: "Once enabled, authentication cannot be turned off.")) {
                        FeatureToggleRow(
                            title: "Require Authentication", icon: AppSymbol.lock,
                            settingId: nil, isOn: draft.authentication,
                            isReady: !draft.authenticationLocked
                        ) {
                            draft.authentication = $0
                        }
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Gateway")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!loaded || !draft.isValid || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task { await load() }
        }
    }

    private func load() async {
        guard !loaded else { return }
        do {
            draft = AIGatewayEditDraft(raw: try await AIService.shared.getAIGatewayRaw(accountId: accountId, id: gatewayId))
            loaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        let body = draft.payload()
        Task {
            do {
                let saved = try await AIService.shared.updateAIGateway(accountId: accountId, id: gatewayId, body: body)
                if let saved { onUpdated?(saved) }
                await onSaved?()
                ToastManager.shared.showSuccess("Gateway Updated")
                dismiss()
            } catch {
                HapticManager.notification(.error)
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}
