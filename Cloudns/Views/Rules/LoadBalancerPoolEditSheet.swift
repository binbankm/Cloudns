import SwiftUI

// MARK: - Load balancer pool editing

struct EditLBPoolSheet: View {
    let pool: LBPool
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var themeAccent

    @State private var name: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: description),
            String(describing: enabled),
            String(describing: minimumOrigins),
            String(describing: monitor),
            String(describing: origins)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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
            UnifiedCardPage {
                UnifiedCardSection(title: Text("Pool Details"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Pool Name", icon: AppSymbol.dnsRecords, text: $name,
                            prompt: String(localized: "e.g. primary-cluster"), isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(title: "Description", icon: AppSymbol.fileText, text: $description)
                        UnifiedCardDivider()
                        FeatureToggleRow(
                            title: "Enable", icon: AppSymbol.dnsRecords,
                            settingId: nil,
                            isOn: $enabled.wrappedValue
                        ) { $enabled.wrappedValue = $0 }
                        UnifiedCardDivider()
                        LBStepperRow(
                            title: "Minimum Healthy Origins", icon: AppSymbol.healthCheck,
                            valueText: "\(minimumOrigins)",
                            value: $minimumOrigins, range: 1 ... max(1, origins.count)
                        )
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Health Monitor", icon: AppSymbol.systemStatus,
                            selection: monitor,
                            options: [FeatureOption(value: "", title: "No Monitor")]
                                + viewModel.monitors.map {
                                    FeatureOption(
                                        value: $0.id,
                                        verbatim: $0.description?.isEmpty == false ? ($0.description ?? $0.id) : $0.id
                                    )
                                }
                        ) { monitor = $0 }
                            .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Only letters, numbers, hyphens and underscores are allowed in pool names.")
                })
                UnifiedCardSection(title: Text("Origins"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach($origins) { $origin in
                            if origin.id != origins.first?.id {
                                UnifiedCardDivider()
                            }
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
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
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                                    HStack(spacing: DesignTokens.Spacing.iconText) {
                                        FeatureRowLabel(title: "Weight", icon: AppSymbol.speed)
                                        Spacer(minLength: DesignTokens.Spacing.md)
                                        Text(verbatim: String(format: "%.2f", origin.weight))
                                            .font(DesignTokens.Typography.caption.monospacedDigit())
                                            .foregroundStyle(themeAccent)
                                            .frame(minWidth: DesignTokens.Layout.weightColumnWidth, alignment: .trailing)
                                    }
                                    Slider(value: $origin.weight, in: 0 ... 1, step: 0.05)
                                        .selectableMenuValue()
                                        .accessibilityLabel(Text("Weight"))
                                        .frame(minHeight: DesignTokens.Touch.minimum)
                                        .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                                }
                                .unifiedCardRow()
                                FeatureDestructiveRow(title: "Remove Origin", icon: AppSymbol.delete) {
                                    origins.removeAll { $0.id == origin.id }
                                }
                            }
                        }
                        if !origins.isEmpty {
                            UnifiedCardDivider()
                        }
                        FeatureButtonRow(
                            title: "Add Origin", icon: AppSymbol.add,
                            trailing: { EmptyView() }
                        ) {
                            origins.append(LBOriginDraft())
                        }
                    }
                }, footer: {
                    FeatureFooter(text: "Weight ranges from 0 to 1. Rows without an address are ignored.")
                })
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .keyboardDismissible()
            .navigationTitle("Edit Origin Pool")
            .onAppear { viewModel.errorMessage = nil }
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
            HStack(spacing: DesignTokens.Spacing.md) {
                Text(verbatim: valueText)
                    .foregroundStyle(themeAccent)
                    .monospacedDigit()
                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
                    .selectableMenuValue()
                    .accessibilityLabel(Text(title))
                    .accessibilityValue(Text(verbatim: valueText))
            }
        } label: {
            FeatureRowLabel(title: title, icon: icon)
        }
        .unifiedCardRow()
    }
}

// MARK: - Shared helpers

@MainActor
func finish(_ ok: Bool, toast: LocalizedStringKey, dismiss: DismissAction) {
    if ok {
        ToastManager.shared.showSuccess(toast)
        dismiss()
    } else {
        HapticManager.notification(.error)
    }
}

@MainActor @ToolbarContentBuilder
func saveToolbar(disabled: Bool, saving: Bool, cancel: @escaping () -> Void, action: @escaping () -> Void) -> some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
        Button("Cancel", action: cancel).disabled(saving)
    }
    ToolbarItem(placement: .confirmationAction) {
        Button(action: action) {
            if saving { ProgressView() } else { Text("Save").fontWeight(DesignTokens.Weight.semibold) }
        }
        .disabled(disabled)
    }
}

// MARK: Region pools

struct LBHeaderDraft: Identifiable, Equatable {
    let id = UUID()
    var name = ""
}

struct LBRegionPoolsEditor: View {
    let title: String
    @Binding var pools: [String]
    let allPools: [LBPool]

    var body: some View {
        UnifiedCardPage {
            UnifiedCardSection {
                UnifiedCardGroup {
                    ForEach(Array(pools.enumerated()), id: \.element) { index, poolId in
                        if index > 0 {
                            UnifiedCardDivider()
                        }
                        IconListRow(
                            title: Text(verbatim: allPools.first { $0.id == poolId }?.name ?? poolId),
                            systemImage: AppSymbol.dnsRecords
                        )
                        .unifiedCardRow()
                        .contextMenu {
                            if index > 0 {
                                Button {
                                    pools.move(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
                                } label: {
                                    Label("Move Up", systemImage: AppSymbol.moveUp)
                                }
                            }
                            if index < pools.count - 1 {
                                Button {
                                    pools.move(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
                                } label: {
                                    Label("Move Down", systemImage: AppSymbol.moveDown)
                                }
                            }
                            Button(role: .destructive) {
                                pools.remove(at: index)
                            } label: {
                                Label("Remove Pool", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityActions {
                            if index > 0 {
                                Button("Move Up") {
                                    pools.move(fromOffsets: IndexSet(integer: index), toOffset: index - 1)
                                }
                            }
                            if index < pools.count - 1 {
                                Button("Move Down") {
                                    pools.move(fromOffsets: IndexSet(integer: index), toOffset: index + 2)
                                }
                            }
                            Button("Remove Pool", role: .destructive) {
                                pools.remove(at: index)
                            }
                        }
                    }
                    let unused = allPools.filter { !pools.contains($0.id) }
                    if !unused.isEmpty {
                        if !pools.isEmpty {
                            UnifiedCardDivider()
                        }
                        Menu {
                            ForEach(unused) { pool in
                                Button(pool.name ?? pool.id) { pools.append(pool.id) }
                            }
                        } label: {
                            FeatureRowLabel(title: "Add Pool", icon: AppSymbol.add)
                                .unifiedCardRow()
                        }
                    }
                }
            } footer: {
                FeatureFooter(text: "Pools are tried in this order. Long-press a pool to change failover priority.")
            }
        }
        .navigationTitle(LocalizedStringKey(title))
        .navigationBarTitleDisplayMode(.inline)
    }
}
