import Combine
import SwiftUI

// MARK: - HealthChecksViewModel

@MainActor
final class HealthChecksViewModel: BaseLoadableViewModel {
    let zoneId: String
    @Published var checks: [HealthCheck] = []
    @Published var isSaving = false

    private let service: ZoneMonitoringServiceProtocol

    init(zoneId: String, service: ZoneMonitoringServiceProtocol = ZoneMonitoringService.shared) {
        self.zoneId = zoneId
        self.service = service
        super.init()
    }

    func load() async {
        await executeLoadingTask {
            self.checks = try await self.service.listHealthChecks(zoneId: self.zoneId)
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Creates (id == nil) or fully updates a health check. Returns an error message, or nil on success.
    func save(draft: HealthCheckDraft, id: String?) async -> String? {
        await perform {
            if let id {
                try await self.service.updateHealthCheck(zoneId: self.zoneId, id: id, body: draft.body())
            } else {
                try await self.service.createHealthCheck(zoneId: self.zoneId, body: draft.body())
            }
        }
    }

    /// Runs the draft once as a preview health check, polls for a result, then always removes the preview.
    /// Returns the outcome, or an error message.
    func preview(draft: HealthCheckDraft, attempts: Int = 6, interval: Duration = .seconds(5)) async -> Result<HealthCheckPreviewOutcome, PreviewError> {
        let created: HealthCheck
        do {
            guard let check = try await service.createHealthCheckPreview(zoneId: zoneId, body: draft.body()) else {
                return .failure(PreviewError(message: String(localized: "Cloudflare did not return a preview.")))
            }
            created = check
        } catch {
            return .failure(PreviewError(message: APIError.formatCloudflareError(error.localizedDescription)))
        }

        var result: Result<HealthCheckPreviewOutcome, PreviewError>
        do {
            var outcome = HealthCheckPreviewOutcome(check: created)
            var remaining = attempts
            while !outcome.isFinal, remaining > 0 {
                try await Task.sleep(for: interval)
                outcome = HealthCheckPreviewOutcome(check: try await service.getHealthCheckPreview(zoneId: zoneId, id: created.id))
                remaining -= 1
            }
            result = .success(outcome)
        } catch is CancellationError {
            result = .success(.pending)
        } catch {
            result = .failure(PreviewError(message: APIError.formatCloudflareError(error.localizedDescription)))
        }
        // The preview is temporary: remove it whatever happened above.
        // One retry — a silently leaked preview counts against the quota.
        do {
            try await service.deleteHealthCheckPreview(zoneId: zoneId, id: created.id)
        } catch {
            try? await service.deleteHealthCheckPreview(zoneId: zoneId, id: created.id)
        }
        return result
    }

    struct PreviewError: Error, Equatable {
        let message: String
    }

    func setSuspended(_ check: HealthCheck, suspended: Bool) async {
        if let error = await perform({
            try await self.service.patchHealthCheck(zoneId: self.zoneId, id: check.id, body: .object(["suspended": .bool(suspended)]))
        }) {
            ToastManager.shared.showError(raw: error)
        }
    }

    func delete(_ check: HealthCheck) async -> String? {
        await perform { try await self.service.deleteHealthCheck(zoneId: self.zoneId, id: check.id) }
    }

    private func perform(_ action: () async throws -> Void) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            try await action()
            await load()
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }
}

// MARK: - HealthChecksView

struct HealthChecksView: View {
    let zoneId: String
    @StateObject private var viewModel: HealthChecksViewModel
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var editing: EditTarget?
    @State private var checkToDelete: HealthCheck?

    struct EditTarget: Identifiable {
        let check: HealthCheck?
        var id: String { check?.id ?? "new" }
    }

    init(zoneId: String) {
        self.zoneId = zoneId
        _viewModel = StateObject(wrappedValue: HealthChecksViewModel(zoneId: zoneId))
    }

    private var tier: PlanTier { planStore.tier(for: zoneId) }
    private var isBlocked: Bool { CloudflareFeatureCatalog.isBlocked(.healthChecks, tier: tier) }
    private var usage: QuotaUsage {
        QuotaUsage(used: viewModel.checks.count, limit: CloudflareFeatureCatalog.quota(.healthChecks, tier: tier))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.load() }) {
            planSection
            if viewModel.hasFetchedData && viewModel.checks.isEmpty && !isBlocked && viewModel.errorMessage == nil {
                UnifiedCardGroup {
                    InlineEmptyRow("No Health Checks")
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add Health Check", icon: AppSymbol.add, trailing: { EmptyView() }) {
                        editing = EditTarget(check: nil)
                    }
                    .disabled(usage.isFull)
                }
            }
            if !viewModel.checks.isEmpty {
                UnifiedCardGroup {
                    ForEach(Array(viewModel.checks.enumerated()), id: \.element.id) { index, check in
                        Button { editing = EditTarget(check: check) } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                HealthCheckRow(check: check)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .accessibilityAction(named: Text(check.suspended ? LocalizedStringKey("Resume") : LocalizedStringKey("Pause"))) {
                            Task { await viewModel.setSuspended(check, suspended: !check.suspended) }
                        }
                        .accessibilityAction(named: Text("Delete")) { checkToDelete = check }
                        .contextMenu {
                            Button {
                                editing = EditTarget(check: check)
                            } label: {
                                Label("Edit Rule", systemImage: AppSymbol.edit)
                            }
                            Button {
                                Task { await viewModel.setSuspended(check, suspended: !check.suspended) }
                            } label: {
                                Label(check.suspended ? LocalizedStringKey("Resume") : LocalizedStringKey("Pause"),
                                      systemImage: check.suspended ? AppSymbol.resume : AppSymbol.pause)
                            }
                            Divider()
                            Button(role: .destructive) {
                                checkToDelete = check
                            } label: {
                                Label("Delete", systemImage: AppSymbol.delete)
                            }
                        }
                        if index < viewModel.checks.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Health Checks…",
            error: viewModel.checks.isEmpty ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.load() } }
        )
        .navigationTitle("Health Checks")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = EditTarget(check: nil) } label: { Image(systemName: AppSymbol.add) }
                    .disabled(isBlocked || usage.isFull)
                    .accessibilityLabel("Add Health Check")
            }
        }
        .sheet(item: $editing) { target in
            HealthCheckEditorSheet(viewModel: viewModel, check: target.check,
                                   allRegionsBlocked: CloudflareFeatureCatalog.isBlocked(.healthCheckAllRegions, tier: tier),
                                   zoneId: zoneId)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Health Check",
            isPresented: Binding(get: { checkToDelete != nil }, set: { if !$0 { checkToDelete = nil } }),
            titleVisibility: .visible,
            presenting: checkToDelete
        ) { check in
            Button("Delete '\(check.name)'", role: .destructive) {
                Task {
                    if let error = await viewModel.delete(check) {
                        ToastManager.shared.showError(raw: error)
                    } else {
                        ToastManager.shared.showSuccess("Health Check Deleted")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Monitoring and notifications for this origin will stop.")
        }
        .task { if !viewModel.hasFetchedData { await viewModel.load() } }
    }

    @ViewBuilder
    private var planSection: some View {
        if isBlocked || !tier.isKnown {
            planCard
        }
        if !isBlocked && viewModel.hasFetchedData {
            QuotaSection(usage: usage, tier: tier)
        }
    }

    private var planCard: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                IconListRow(title: Text("Standalone Health Checks"), systemImage: AppSymbol.healthCheck) {
                    PlanBadge(feature: .healthChecks, zoneId: zoneId)
                }
                .unifiedCardRow()
                if isBlocked {
                    UnifiedCardDivider()
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        InlineEmptyRow("Health Checks are not available on the Free plan.")
                        CloudflareUpgradeLink()
                    }
                    .iconColumnTextIndent()
                    .unifiedCardRow()
                }
            }
        } footer: {
            FeatureFooter(
                text: """
                Cloudflare probes the origin from its edge and marks it healthy or unhealthy. \
                Allow the Cloudflare-Healthchecks user agent if your firewall blocks it.
                """
            )
        }
    }
}

// MARK: - HealthCheckRow

struct HealthCheckRow: View {
    let check: HealthCheck

    private var tone: StatusTone {
        if check.suspended { return .inactive }
        switch check.status {
        case "healthy": return .success
        case "unhealthy": return .error
        default: return .inactive
        }
    }

    private var statusText: LocalizedStringKey {
        if check.suspended { return "Paused" }
        switch check.status {
        case "healthy": return "Healthy"
        case "unhealthy": return "Unhealthy"
        default: return "Waiting for first check"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
            IconListRow(
                title: Text(verbatim: check.name),
                subtitle: Text(verbatim: "\(check.type) · \(check.address)"),
                systemImage: AppSymbol.healthCheck,
                tone: tone
            ) {
                Text(statusText)
                    .capsuleBadge(.status(tone))
            }
            if let reason = check.failureReason, check.status == "unhealthy" {
                Text(verbatim: reason)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(StatusTone.error.textColor)
                    .lineLimit(2)
                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
