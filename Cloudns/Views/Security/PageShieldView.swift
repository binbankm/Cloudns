import Combine
import SwiftUI

// MARK: - PageShieldViewModel

@MainActor
final class PageShieldViewModel: BaseLoadableViewModel {
    let zoneId: String
    @Published var settings: PageShieldSettings?
    @Published var resources: [PageShieldResourceKind: [PageShieldResource]] = [:]
    @Published var resourceErrors: [PageShieldResourceKind: String] = [:]
    @Published var policies: [PageShieldPolicy] = []
    @Published var policiesError: String?
    @Published var isSaving = false
    @Published var saveError: String?
    @Published var isLoadingDetails = false

    private let service: ZoneMonitoringServiceProtocol

    init(zoneId: String, service: ZoneMonitoringServiceProtocol = ZoneMonitoringService.shared) {
        self.zoneId = zoneId
        self.service = service
        super.init()
    }

    func load(allowedKinds: [PageShieldResourceKind]) async {
        await executeLoadingTask {
            self.settings = try await self.service.getPageShieldSettings(zoneId: self.zoneId)
        }
        isLoadingDetails = true
        defer { isLoadingDetails = false }
        for kind in allowedKinds {
            await loadResources(kind)
        }
        do {
            policies = try await service.listPageShieldPolicies(zoneId: zoneId)
            policiesError = nil
        } catch {
            policiesError = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    func loadResources(_ kind: PageShieldResourceKind) async {
        do {
            resources[kind] = try await service.listPageShieldResources(zoneId: zoneId, kind: kind)
            resourceErrors[kind] = nil
        } catch {
            resourceErrors[kind] = APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Creates (id == nil) or replaces a content security rule. Returns an error message, or nil on success.
    func savePolicy(_ draft: PageShieldPolicyDraft, id: String?) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            if let id {
                try await service.updatePageShieldPolicy(zoneId: zoneId, id: id, body: draft.body)
            } else {
                try await service.createPageShieldPolicy(zoneId: zoneId, body: draft.body)
            }
            do {
                policies = try await service.listPageShieldPolicies(zoneId: zoneId)
                policiesError = nil
            } catch {
                // Saved, but the list could not be refreshed: say so instead of
                // silently showing the stale list as if it were current.
                policiesError = APIError.formatCloudflareError(error.localizedDescription)
            }
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    /// Removes the row only after Cloudflare confirms the delete.
    func deletePolicy(_ policy: PageShieldPolicy) async -> String? {
        isSaving = true
        defer { isSaving = false }
        do {
            try await service.deletePageShieldPolicy(zoneId: zoneId, id: policy.id)
            policies.removeAll { $0.id == policy.id }
            return nil
        } catch {
            return APIError.formatCloudflareError(error.localizedDescription)
        }
    }

    func save(_ newSettings: PageShieldSettings) async -> Bool {
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        do {
            settings = try await service.updatePageShieldSettings(zoneId: zoneId, settings: newSettings)
            return true
        } catch {
            saveError = APIError.formatCloudflareError(error.localizedDescription)
            return false
        }
    }
}

// MARK: - PageShieldView

struct PageShieldView: View {
    let zoneId: String
    @StateObject private var viewModel: PageShieldViewModel
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var kind: PageShieldResourceKind = .scripts
    @State private var pendingSettings: PageShieldSettings?
    @State private var policyEditor: PolicyEditorTarget?
    @State private var policyToDelete: PageShieldPolicy?

    private enum PolicyEditorTarget: Identifiable {
        case new
        case edit(PageShieldPolicy)
        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let policy): return policy.id
            }
        }
    }

    init(zoneId: String) {
        self.zoneId = zoneId
        _viewModel = StateObject(wrappedValue: PageShieldViewModel(zoneId: zoneId))
    }

    private var tier: PlanTier { planStore.tier(for: zoneId) }

    private func isBlocked(_ kind: PageShieldResourceKind) -> Bool {
        CloudflareFeatureCatalog.isBlocked(kind.feature, tier: tier)
    }

    private var allowedKinds: [PageShieldResourceKind] {
        PageShieldResourceKind.allCases.filter { !isBlocked($0) }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: {
            await planStore.ensureLoaded(zoneId: zoneId)
            await viewModel.load(allowedKinds: allowedKinds)
        }) {
            FeatureHintSection(summary: "Monitor scripts, connections, and cookies")

            if let settings = viewModel.settings {
                settingsSection(settings)
                PlanAwareErrorSection(message: viewModel.saveError)
                resourcesSection
                policiesSection
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Client-Side Security…",
            error: viewModel.settings == nil ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.load(allowedKinds: allowedKinds) } }
        )
        .navigationTitle("Client-Side Security")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
        .confirmationDialog(
            "Turn Off Client-Side Security",
            isPresented: Binding(get: { pendingSettings != nil }, set: { if !$0 { pendingSettings = nil } }),
            titleVisibility: .visible,
            presenting: pendingSettings
        ) { newSettings in
            Button("Turn Off", role: .destructive) {
                Task { _ = await viewModel.save(newSettings) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Scripts, connections and cookies will no longer be monitored on this zone.")
        }
        .sheet(item: $policyEditor) { target in
            Group {
                switch target {
                case .new:
                    PageShieldPolicyEditorSheet(viewModel: viewModel, policy: nil)
                case .edit(let policy):
                    PageShieldPolicyEditorSheet(viewModel: viewModel, policy: policy)
                }
            }
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Delete Rule",
            isPresented: Binding(get: { policyToDelete != nil }, set: { if !$0 { policyToDelete = nil } }),
            titleVisibility: .visible,
            presenting: policyToDelete
        ) { policy in
            Button("Delete", role: .destructive) {
                Task {
                    if let error = await viewModel.deletePolicy(policy) {
                        ToastManager.shared.showError(raw: error)
                    } else {
                        ToastManager.shared.showSuccess("Rule Deleted")
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This content security rule will be removed from the zone.")
        }
        .task {
            await planStore.ensureLoaded(zoneId: zoneId)
            if !viewModel.hasFetchedData { await viewModel.load(allowedKinds: allowedKinds) }
        }
        .onChange(of: kind) { newKind in
            // A kind that was plan-blocked (or unknown) at first load has no data yet.
            if viewModel.resources[newKind] == nil, !isBlocked(newKind) {
                Task { await viewModel.loadResources(newKind) }
            }
        }
    }

    private func settingsSection(_ settings: PageShieldSettings) -> some View {
        UnifiedCardSection(
            title: Text("Settings"),
            titleBadge: PlanBadge(feature: .pageShieldScripts, zoneId: zoneId),
            content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Enable Monitoring", icon: AppSymbol.clientSide,
                        settingId: nil,
                        isOn: settings.enabled, isReady: !viewModel.isSaving
                    ) { newValue in
                        var next = settings
                        next.enabled = newValue
                        if newValue {
                            Task { _ = await viewModel.save(next) }
                        } else {
                            pendingSettings = next
                        }
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Use Cloudflare Reporting Endpoint", icon: AppSymbol.send,
                        settingId: nil,
                        isOn: settings.useCloudflareReportingEndpoint, isReady: !viewModel.isSaving && settings.enabled
                    ) { settingBinding(settings, \.useCloudflareReportingEndpoint).wrappedValue = $0 }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Analyze Connection URL Paths", icon: AppSymbol.routing,
                        settingId: nil,
                        isOn: settings.useConnectionURLPath, isReady: !viewModel.isSaving && settings.enabled
                    ) { settingBinding(settings, \.useConnectionURLPath).wrappedValue = $0 }
                }
            },
            footer: {
                FeatureFooter(
                    text: "Formerly Page Shield. Script monitoring is available on every plan; connection and cookie monitoring need Business or higher."
                )
            }
        )
        .disabled(viewModel.isSaving)
    }

    private func settingBinding(_ settings: PageShieldSettings, _ keyPath: WritableKeyPath<PageShieldSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { newValue in
                var next = settings
                next[keyPath: keyPath] = newValue
                Task { _ = await viewModel.save(next) }
            }
        )
    }

    @ViewBuilder
    private var resourcesSection: some View {
        Picker("Resource Type", selection: $kind) {
            Text("Scripts").tag(PageShieldResourceKind.scripts)
            Text("Connections").tag(PageShieldResourceKind.connections)
            Text("Cookies").tag(PageShieldResourceKind.cookies)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.vertical, DesignTokens.Spacing.xs)
        if isBlocked(kind) {
            UnifiedCardGroup {
                IconListRow(
                    title: Text("This monitor is not included in the current plan."),
                    systemImage: AppSymbol.lock
                ) {
                    PlanBadge(feature: kind.feature, zoneId: zoneId)
                }
                .unifiedCardRow()
                UnifiedCardDivider()
                CloudflareUpgradeLink()
                    .iconColumnTextIndent()
                    .unifiedCardRow()
            }
        } else if let error = viewModel.resourceErrors[kind] {
            PlanAwareErrorSection(message: error)
        } else {
            let items = viewModel.resources[kind] ?? []
            UnifiedCardSection(title: Text("Detected (\(items.count))")) {
                UnifiedCardGroup {
                    if items.isEmpty && viewModel.isLoadingDetails {
                        HStack(spacing: DesignTokens.Spacing.lg) {
                            ProgressView()
                            Text("Loading…").foregroundStyle(.secondary)
                        }
                        .unifiedCardRow()
                    } else if items.isEmpty {
                        InlineEmptyRow("Nothing detected yet.")
                            .unifiedCardRow()
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        NavigationLink {
                            PageShieldResourceDetailView(resource: item)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                PageShieldResourceRow(resource: item)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        if index < items.count - 1 {
                            UnifiedCardDivider()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var policiesSection: some View {
        PlanAwareErrorSection(message: viewModel.policiesError)
        UnifiedCardSection(
            title: Text("Content Security Rules"),
            titleBadge: PlanBadge(feature: .pageShieldPolicies, zoneId: zoneId),
            content: {
                UnifiedCardGroup {
                    if viewModel.policies.isEmpty && viewModel.isLoadingDetails {
                        HStack(spacing: DesignTokens.Spacing.lg) {
                            ProgressView()
                            Text("Loading…").foregroundStyle(.secondary)
                        }
                        .unifiedCardRow()
                        UnifiedCardDivider()
                    } else if viewModel.policies.isEmpty {
                        InlineEmptyRow("No content security rules.")
                            .unifiedCardRow()
                        UnifiedCardDivider()
                    }
                    ForEach(viewModel.policies) { policy in
                        Button {
                            policyEditor = .edit(policy)
                        } label: {
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                                IconListRow(
                                    title: Text(verbatim: policy.description.isEmpty ? policy.id : policy.description),
                                    subtitle: APIValueLabel.text(policy.action),
                                    systemImage: AppSymbol.shield,
                                    isActive: policy.enabled
                                ) {
                                    if !policy.enabled {
                                        Text("Off")
                                            .capsuleBadge(.neutral)
                                    }
                                }
                                RuleExpressionText(expression: policy.expression)
                                    .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                policyEditor = .edit(policy)
                            } label: {
                                Label("Edit Rule", systemImage: AppSymbol.edit)
                            }
                            Divider()
                            Button(role: .destructive) {
                                policyToDelete = policy
                            } label: {
                                Label("Delete Rule", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete Rule")) { policyToDelete = policy }
                        UnifiedCardDivider()
                    }
                    FeatureButtonRow(
                        title: "Add Rule", icon: AppSymbol.add,
                        identifier: "pageshield-add-policy",
                        trailing: { EmptyView() }
                    ) {
                        policyEditor = .new
                    }
                    .disabled(viewModel.isSaving)
                }
            },
            footer: {
                FeatureFooter(
                    text: """
                    Content security rules need the Client-Side Security Advanced add-on. \
                    Without it Cloudflare rejects new rules (limit 0) and the reason is shown here.
                    """
                )
            }
        )
    }
}

// MARK: - PageShieldResourceRow

struct PageShieldResourceRow: View {
    let resource: PageShieldResource

    var body: some View {
        IconListRow(
            title: Text(verbatim: resource.title),
            subtitle: resource.lastSeenAt.map { Text("Last seen \(String($0.prefix(10)))") },
            systemImage: AppSymbol.clientSide,
            tone: resource.isFlaggedMalicious ? .error : nil
        ) {
            if resource.isFlaggedMalicious {
                Image(systemName: AppSymbol.warning)
                    .foregroundStyle(StatusTone.error.textColor)
                    .accessibilityLabel("Reported Malicious")
            }
        }
    }
}

// MARK: - PageShieldResourceDetailView

struct PageShieldResourceDetailView: View {
    let resource: PageShieldResource

    private var headerBadges: [HeaderBadge] {
        resource.isFlaggedMalicious
            ? [HeaderBadge("Reported Malicious", style: .status(.error))]
            : []
    }

    var body: some View {
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.clientSide,
                title: resource.title,
                subtitle: resource.host.flatMap { $0.isEmpty ? nil : $0 },
                badges: headerBadges
            )
            if resource.firstSeenAt != nil || resource.lastSeenAt != nil {
                UnifiedCardSection(title: "Overview") {
                    UnifiedCardGroup {
                        if let first = resource.firstSeenAt {
                            LabeledValueRow(
                                title: "First Seen",
                                value: DateFormatters.formatISO8601ToDisplay(first)
                            )
                        }
                        if resource.firstSeenAt != nil && resource.lastSeenAt != nil {
                            UnifiedCardDivider()
                        }
                        if let last = resource.lastSeenAt {
                            LabeledValueRow(
                                title: "Last Seen",
                                value: DateFormatters.formatISO8601ToDisplay(last)
                            )
                        }
                    }
                }
            }
            if !resource.detail.isEmpty {
                UnifiedCardSection(title: "Details") {
                    UnifiedCardGroup {
                        ForEach(Array(resource.detail.enumerated()), id: \.element.id) { index, row in
                            LabeledValueRow(
                                title: LocalizedStringKey(row.key),
                                value: row.value,
                                isTechnical: true
                            )
                            if index < resource.detail.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
            if !resource.pageURLs.isEmpty {
                UnifiedCardSection(title: "Seen On Pages") {
                    UnifiedCardGroup {
                        ForEach(Array(resource.pageURLs.enumerated()), id: \.element) { index, url in
                            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                                ListRowIcon(icon: AppSymbol.link)
                                Text(verbatim: url)
                                    .font(DesignTokens.Typography.caption.monospaced())
                                    .displayValue()
                                    .textSelection(.enabled)
                            }
                            .unifiedCardRow()
                            if index < resource.pageURLs.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - PageShieldPolicyEditorSheet

struct PageShieldPolicyEditorSheet: View {
    @ObservedObject var viewModel: PageShieldViewModel
    let policy: PageShieldPolicy?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: PageShieldPolicyDraft
    @State private var errorText: String?
    @State private var showingDiscardConfirm = false
    private let initialDraft: PageShieldPolicyDraft
    private var hasChanges: Bool { draft != initialDraft }

    init(viewModel: PageShieldViewModel, policy: PageShieldPolicy?) {
        self.viewModel = viewModel
        self.policy = policy
        let initial = policy.map(PageShieldPolicyDraft.init(policy:)) ?? PageShieldPolicyDraft()
        _draft = State(initialValue: initial)
        initialDraft = initial
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledFormField(title: "Description", icon: AppSymbol.fileText, text: $draft.description)
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Action", icon: AppSymbol.boltShield,
                        selection: draft.action,
                        options: PageShieldPolicyDraft.actions.map {
                            FeatureOption(value: $0, titleText: APIValueLabel.text($0))
                        }
                    ) { draft.action = $0 }
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Enable", icon: AppSymbol.shield,
                        settingId: nil,
                        isOn: $draft.enabled.wrappedValue
                    ) { $draft.enabled.wrappedValue = $0 }
                }
                UnifiedCardSection(title: Text("When Incoming Requests Match"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        TextEditor(text: $draft.expression)
                            .scrollContentBackground(.hidden)
                            .font(DesignTokens.Typography.footnote.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeightCompact)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    }
                }, footer: {
                    FeatureFooter(verbatim: "ends_with(http.request.uri.path, \"/checkout\")")
                })
                UnifiedCardSection(title: Text("Content Security Policy"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        TextEditor(text: $draft.value)
                            .scrollContentBackground(.hidden)
                            .font(DesignTokens.Typography.footnote.monospaced())
                            .frame(minHeight: DesignTokens.Layout.editorMinHeightCompact)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, DesignTokens.Spacing.md)
                    }
                }, footer: {
                    FeatureFooter(verbatim: "script-src 'self';")
                })
                PlanAwareErrorSection(message: errorText)
            }
            .keyboardDismissible()
            .navigationTitle(policy == nil ? LocalizedStringKey("New Rule") : LocalizedStringKey("Edit Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { showingDiscardConfirm = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button(policy == nil ? LocalizedStringKey("Create") : LocalizedStringKey("Save")) {
                            Task { await save() }
                        }
                        .disabled(viewModel.isSaving)
                    }
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving || hasChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
    }

    private func save() async {
        if let message = draft.validationError {
            errorText = message
            return
        }
        errorText = await viewModel.savePolicy(draft, id: policy?.id)
        if errorText == nil {
            ToastManager.shared.showSuccess(policy == nil ? LocalizedStringKey("Rule Created") : LocalizedStringKey("Rule Saved"))
            dismiss()
        }
    }
}
