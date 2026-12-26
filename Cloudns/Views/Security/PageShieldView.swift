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
    @Published var isSaving = false
    @Published var saveError: String?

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
        for kind in allowedKinds {
            await loadResources(kind)
        }
        policies = (try? await service.listPageShieldPolicies(zoneId: zoneId)) ?? []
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
            policies = (try? await service.listPageShieldPolicies(zoneId: zoneId)) ?? policies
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
        List {
            FeatureHintSection(summary: "Monitor scripts, connections, and cookies")

            if let settings = viewModel.settings {
                settingsSection(settings)
                PlanAwareErrorSection(message: viewModel.saveError)
                resourcesSection
                policiesSection
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Client-Side Security…",
            errorMessage: viewModel.settings == nil ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.load(allowedKinds: allowedKinds) } }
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
            switch target {
            case .new:
                PageShieldPolicyEditorSheet(viewModel: viewModel, policy: nil)
            case .edit(let policy):
                PageShieldPolicyEditorSheet(viewModel: viewModel, policy: policy)
            }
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
        .refreshable { await viewModel.load(allowedKinds: allowedKinds) }
        .task { if !viewModel.hasFetchedData { await viewModel.load(allowedKinds: allowedKinds) } }
    }

    private func settingsSection(_ settings: PageShieldSettings) -> some View {
        Section {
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
            FeatureToggleRow(
                title: "Use Cloudflare Reporting Endpoint", icon: AppSymbol.send,
                settingId: nil,
                isOn: settings.useCloudflareReportingEndpoint, isReady: !viewModel.isSaving
            ) { settingBinding(settings, \.useCloudflareReportingEndpoint).wrappedValue = $0 }
            FeatureToggleRow(
                title: "Analyze Connection URL Paths", icon: AppSymbol.routing,
                settingId: nil,
                isOn: settings.useConnectionURLPath, isReady: !viewModel.isSaving
            ) { settingBinding(settings, \.useConnectionURLPath).wrappedValue = $0 }
        } header: {
            HStack {
                Text("Settings")
                Spacer()
                PlanBadge(feature: .pageShieldScripts, zoneId: zoneId)
            }
        } footer: {
            FeatureFooter(
                text: "Formerly Page Shield. Script monitoring is available on every plan; connection and cookie monitoring need Business or higher."
            )
        }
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
        Section {
            Picker("Resource Type", selection: $kind) {
                Text("Scripts").tag(PageShieldResourceKind.scripts)
                Text("Connections").tag(PageShieldResourceKind.connections)
                Text("Cookies").tag(PageShieldResourceKind.cookies)
            }
            .pickerStyle(.segmented)
        }
        if isBlocked(kind) {
            Section {
                IconListRow(
                    title: Text("This monitor is not included in the current plan."),
                    systemImage: AppSymbol.lock
                ) {
                    PlanBadge(feature: kind.feature, zoneId: zoneId)
                }
                CloudflareUpgradeLink()
            }
        } else if let error = viewModel.resourceErrors[kind] {
            PlanAwareErrorSection(message: error)
        } else {
            let items = viewModel.resources[kind] ?? []
            Section("Detected (\(items.count))") {
                if items.isEmpty {
                    InlineEmptyRow("Nothing detected yet.")
                }
                ForEach(items) { item in
                    NavigationLink {
                        PageShieldResourceDetailView(resource: item)
                    } label: {
                        PageShieldResourceRow(resource: item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var policiesSection: some View {
        Section {
            if viewModel.policies.isEmpty {
                InlineEmptyRow("No content security rules.")
            }
            ForEach(viewModel.policies) { policy in
                Button {
                    policyEditor = .edit(policy)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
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
                            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    ConfirmDeleteSwipeButton { policyToDelete = policy }
                }
            }
            FeatureButtonRow(
                title: "Add Rule", icon: AppSymbol.add,
                identifier: "pageshield-add-policy",
                trailing: { RowChevron() }
            ) {
                policyEditor = .new
            }
            .disabled(viewModel.isSaving)
        } header: {
            HStack {
                Text("Content Security Rules")
                Spacer()
                PlanBadge(feature: .pageShieldPolicies, zoneId: zoneId)
            }
        } footer: {
            FeatureFooter(
                text: """
                Content security rules need the Client-Side Security Advanced add-on. \
                Without it Cloudflare rejects new rules (limit 0) and the reason is shown here.
                """
            )
        }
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
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.clientSide,
                    title: resource.title,
                    subtitle: resource.host.flatMap { $0.isEmpty ? nil : $0 },
                    badges: headerBadges
                )
                .cardListRow()
            }
            if resource.firstSeenAt != nil || resource.lastSeenAt != nil {
                Section("Overview") {
                    if let first = resource.firstSeenAt {
                        LabeledValueRow(
                            title: "First Seen",
                            value: DateFormatters.formatISO8601ToDisplay(first)
                        )
                    }
                    if let last = resource.lastSeenAt {
                        LabeledValueRow(
                            title: "Last Seen",
                            value: DateFormatters.formatISO8601ToDisplay(last)
                        )
                    }
                }
            }
            if !resource.detail.isEmpty {
                Section("Details") {
                    ForEach(resource.detail) { row in
                        LabeledValueRow(
                            title: LocalizedStringKey(row.key),
                            value: row.value,
                            isTechnical: true
                        )
                    }
                }
            }
            if !resource.pageURLs.isEmpty {
                Section("Seen On Pages") {
                    ForEach(resource.pageURLs, id: \.self) { url in
                        HStack(alignment: .firstTextBaseline, spacing: LayoutSpacing.iconText) {
                            ListRowIcon(icon: AppSymbol.link)
                            Text(verbatim: url)
                                .font(.caption.monospaced())
                                .displayValue()
                                .textSelection(.enabled)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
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

    init(viewModel: PageShieldViewModel, policy: PageShieldPolicy?) {
        self.viewModel = viewModel
        self.policy = policy
        _draft = State(initialValue: policy.map(PageShieldPolicyDraft.init(policy:)) ?? PageShieldPolicyDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Description", icon: AppSymbol.fileText, text: $draft.description)
                    Picker(selection: $draft.action) {
                        ForEach(PageShieldPolicyDraft.actions, id: \.self) { action in
                            APIValueLabel.text(action).tag(action)
                        }
                    } label: {
                        FeatureRowLabel(title: "Action", icon: AppSymbol.shield)
                    }
                    .selectableMenuValue()
                    FeatureToggleRow(
                        title: "Enable", icon: AppSymbol.shield,
                        settingId: nil,
                        isOn: $draft.enabled.wrappedValue
                    ) { $draft.enabled.wrappedValue = $0 }
                }
                Section {
                    TextEditor(text: $draft.expression)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("When Incoming Requests Match")
                } footer: {
                    FeatureFooter(verbatim: "ends_with(http.request.uri.path, \"/checkout\")")
                }
                Section {
                    TextEditor(text: $draft.value)
                        .font(.footnote.monospaced())
                        .frame(minHeight: 60)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Content Security Policy")
                } footer: {
                    FeatureFooter(verbatim: "script-src 'self';")
                }
                PlanAwareErrorSection(message: errorText)
            }
            .keyboardDismissible()
            .navigationTitle(policy == nil ? LocalizedStringKey("New Rule") : LocalizedStringKey("Edit Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewModel.isSaving {
                        ProgressView()
                    } else {
                        Button(policy == nil ? LocalizedStringKey("Create") : LocalizedStringKey("Save")) {
                            Task { await save() }
                        }
                    }
                }
            }
            .interactiveDismissDisabled(viewModel.isSaving)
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
