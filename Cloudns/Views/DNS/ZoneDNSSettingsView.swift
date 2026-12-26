import Combine
import SwiftUI

// MARK: - ZoneDNSSettingsViewModel

@MainActor
final class ZoneDNSSettingsViewModel: BaseLoadableViewModel {
    @Published var original: ZoneDNSSettingsDraft?
    @Published var draft: ZoneDNSSettingsDraft?
    @Published var isSaving = false
    @Published var saveError: String?

    private let service: ZoneDNSSettingsServiceProtocol

    init(service: ZoneDNSSettingsServiceProtocol = ZoneDNSSettingsService.shared) {
        self.service = service
        super.init()
    }

    var hasChanges: Bool {
        guard let draft, let original else { return false }
        return draft.patchBody(comparedTo: original) != nil
    }

    func load(zoneId: String) async {
        await executeLoadingTask {
            let raw = try await self.service.getZoneDNSSettings(zoneId: zoneId)
            let parsed = ZoneDNSSettingsDraft(json: raw)
            self.original = parsed
            self.draft = parsed
        }
    }

    func save(zoneId: String) async -> Bool {
        guard let draft, let original else { return false }
        if let message = draft.validationError {
            saveError = message
            return false
        }
        guard let body = draft.patchBody(comparedTo: original) else { return true }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            let raw = try await service.updateZoneDNSSettings(zoneId: zoneId, body: body)
            let parsed = ZoneDNSSettingsDraft(json: raw)
            self.original = parsed
            self.draft = parsed
            return true
        } catch {
            saveError = APIError.formatCloudflareError(error.localizedDescription)
            return false
        }
    }
}

// MARK: - ZoneDNSSettingsView

struct ZoneDNSSettingsView: View {
    let zoneId: String

    @StateObject private var viewModel = ZoneDNSSettingsViewModel()
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var showingSaveConfirm = false

    private var flattenBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.dnsFlattenAllCNAMEs, tier: planStore.tier(for: zoneId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "CNAME flattening, nameserver TTL, and SOA")

            if viewModel.draft != nil {
                flatteningSection
                nameserverSection
                soaSection
                infoSection
                PlanAwareErrorSection(message: viewModel.saveError)
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading DNS Settings…",
            error: viewModel.draft == nil ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.load(zoneId: zoneId) } }
        )
        .keyboardDismissible()
        .navigationTitle("DNS Settings")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isSaving {
                    ProgressView()
                } else {
                    Button("Save") { showingSaveConfirm = true }
                        .disabled(!viewModel.hasChanges)
                }
            }
        }
        .confirmationDialog("Save DNS Settings", isPresented: $showingSaveConfirm, titleVisibility: .visible) {
            Button("Save Changes") {
                Task {
                    if await viewModel.save(zoneId: zoneId) {
                        ToastManager.shared.showSuccess("DNS Settings Saved")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nameserver and SOA changes affect how resolvers and secondary servers see this zone.")
        }
        // Never overwrite unsaved edits with a pull-to-refresh.
        .refreshable { if !viewModel.hasChanges { await viewModel.load(zoneId: zoneId) } }
        .task {
            if !viewModel.hasFetchedData { await viewModel.load(zoneId: zoneId) }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<ZoneDNSSettingsDraft, T>, fallback: T) -> Binding<T> {
        Binding(
            get: { viewModel.draft?[keyPath: keyPath] ?? fallback },
            set: { viewModel.draft?[keyPath: keyPath] = $0 }
        )
    }

    private var flatteningSection: some View {
        Section {
            FeatureToggleRow(
                title: "Flatten All CNAME Records", icon: AppSymbol.link,
                settingId: nil,
                isOn: binding(\.flattenAllCNAMEs, fallback: false).wrappedValue,
                isReady: !(flattenBlocked && viewModel.original?.flattenAllCNAMEs != true),
                badge: PlanBadge(feature: .dnsFlattenAllCNAMEs, zoneId: zoneId)
            ) { binding(\.flattenAllCNAMEs, fallback: false).wrappedValue = $0 }
        } header: {
            Text("CNAME Flattening")
        } footer: {
            FeatureFooter(
                text: "The CNAME at the zone apex is always flattened. Flattening every CNAME can break third-party verification that expects the CNAME itself."
            )
        }
    }

    private var nameserverSection: some View {
        Section {
            FeatureToggleRow(
                title: "Multi-provider DNS", icon: AppSymbol.network,
                settingId: nil,
                isOn: binding(\.multiProvider, fallback: false).wrappedValue
            ) { binding(\.multiProvider, fallback: false).wrappedValue = $0 }
            secondsField("NS Record TTL", icon: AppSymbol.clock, value: binding(\.nsTTL, fallback: 86_400), range: ZoneDNSSettingsDraft.nsTTLRange)
        } header: {
            Text("Nameservers")
        } footer: {
            FeatureFooter(
                text: "Multi-provider DNS activates the zone even when non-Cloudflare NS records exist and respects NS records at the apex."
            )
        }
    }

    private var soaSection: some View {
        Section {
            LabeledFormField(
                title: "Primary Nameserver (MNAME)", icon: AppSymbol.dnsRecords,
                text: binding(\.soaMName, fallback: ""),
                keyboard: .URL, isTechnical: true
            )
            LabeledFormField(
                title: "Administrator Email (RNAME)", icon: AppSymbol.email,
                text: binding(\.soaRName, fallback: ""),
                keyboard: .emailAddress, isTechnical: true
            )
            secondsField("SOA TTL", icon: AppSymbol.clock, value: binding(\.soaTTL, fallback: 3600), range: ZoneDNSSettingsDraft.soaTTLRange)
            secondsField("Refresh", icon: AppSymbol.sync, value: binding(\.soaRefresh, fallback: 10_000), range: ZoneDNSSettingsDraft.refreshRange)
            secondsField("Retry", icon: AppSymbol.refresh, value: binding(\.soaRetry, fallback: 2400), range: ZoneDNSSettingsDraft.retryRange)
            secondsField("Expire", icon: AppSymbol.pending, value: binding(\.soaExpire, fallback: 604_800), range: ZoneDNSSettingsDraft.expireRange)
            secondsField("Minimum TTL", icon: AppSymbol.timer, value: binding(\.soaMinTTL, fallback: 1800), range: ZoneDNSSettingsDraft.minTTLRange)
        } header: {
            Text("SOA Record")
        } footer: {
            FeatureFooter(text: "Leave MNAME empty to use the Cloudflare-assigned primary nameserver.")
        }
    }

    @ViewBuilder
    private var infoSection: some View {
        if let draft = viewModel.draft {
            Section("Zone") {
                LabeledValueRow(
                    title: "Zone Mode",
                    value: draft.zoneMode.map { APIValueLabel.string($0) } ?? "",
                    emptyText: "Unknown"
                )
                LabeledValueRow(
                    title: "Nameserver Type",
                    value: draft.nameserverType.map { APIValueLabel.string($0) } ?? "",
                    emptyText: "Unknown"
                )
                if let overrides = draft.secondaryOverrides {
                    LabeledValueRow(
                        title: "Secondary DNS Overrides",
                        value: overrides ? String(localized: "On") : String(localized: "Off")
                    )
                }
            }
        }
    }

    private func secondsField(
        _ title: LocalizedStringKey, icon: String, value: Binding<Int>, range: ClosedRange<Int>
    ) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("Seconds", value: value, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(range.contains(value.wrappedValue) ? Color.primary : StatusTone.error.textColor)
                    .frame(maxWidth: 120)
                Text(verbatim: "s")
                    .foregroundStyle(.secondary)
            }
        } label: {
            FeatureRowLabel(title: title, icon: icon)
        }
    }
}
