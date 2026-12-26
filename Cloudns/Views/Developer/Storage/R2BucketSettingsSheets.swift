import SwiftUI

// MARK: - R2 lifecycle section (Phase 3b)

struct R2LifecycleSection: View {
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject var viewModel: R2BucketSettingsViewModel
    @Binding var editingIndex: Int?
    @Binding var showingEditor: Bool

    @State private var indexToDelete: Int?
    @State private var showingDeleteConfirm = false

    var body: some View {
        Section {
            if let error = viewModel.lifecycleError {
                PlanAwareErrorSection.Row(message: error)
            } else if viewModel.lifecycleRules.isEmpty {
                InlineEmptyRow("No lifecycle rules configured.")
            } else {
                ForEach(Array(viewModel.lifecycleRules.enumerated()), id: \.offset) { index, rule in
                    row(rule, index: index)
                }
            }
            FeatureButtonRow(title: "Add Lifecycle Rule", icon: AppSymbol.add, trailing: { RowChevron() }) {
                editingIndex = nil
                showingEditor = true
            }
            .disabled(viewModel.lifecycleError != nil)
        } header: {
            Text("Lifecycle Rules (\(viewModel.lifecycleRules.count))")
        } footer: {
            FeatureFooter(
                text: "Automatically delete objects, abort incomplete multipart uploads, or move objects to Infrequent Access after a number of days."
            )
        }
        .confirmationDialog("Delete Lifecycle Rule", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            if let index = indexToDelete {
                Button("Delete Lifecycle Rule", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteLifecycleRule(at: index) }) {
                            ToastManager.shared.showSuccess("Lifecycle Rule Deleted")
                        }
                        indexToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) { indexToDelete = nil }
        } message: {
            Text("Objects already deleted by this rule cannot be recovered. Future objects will no longer be affected.")
        }
    }

    private func row(_ rule: R2LifecycleRuleDraft, index: Int) -> some View {
        IconListRow(
            title: Text(verbatim: rule.id),
            subtitle: Text(
                verbatim: (rule.prefix.isEmpty
                    ? String(localized: "All objects")
                    : String(localized: "Prefix: \(rule.prefix)"))
                    + (summary(rule).isEmpty ? "" : "\n" + summary(rule))
            ),
            systemImage: AppSymbol.history,
            isActive: rule.enabled
        ) {
            Toggle("Enable", isOn: Binding(
                get: { rule.enabled },
                set: { newValue in Task { await viewModel.toggleLifecycleRule(at: index, enabled: newValue) } }
            ))
            .labelsHidden()
        }
        // Tap edits, the trailing switch toggles: both stay reachable, and the
        // same actions are in the context menu / swipe for discoverability.
        .contentShape(Rectangle())
        .onTapGesture {
            editingIndex = index
            showingEditor = true
        }
        .accessibilityAction(named: Text("Edit")) {
            editingIndex = index
            showingEditor = true
        }
        .contextMenu {
            Button {
                editingIndex = index
                showingEditor = true
            } label: {
                Label("Edit", systemImage: AppSymbol.edit)
            }
            Button(role: .destructive) {
                indexToDelete = index
                showingDeleteConfirm = true
            } label: {
                Label("Delete", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ConfirmDeleteSwipeButton {
                indexToDelete = index
                showingDeleteConfirm = true
                HapticManager.impact(.medium)
            }
            Button {
                editingIndex = index
                showingEditor = true
            } label: {
                Label("Edit", systemImage: AppSymbol.edit)
            }
            .tint(themeAccent)
        }
    }

    private func summary(_ rule: R2LifecycleRuleDraft) -> String {
        var parts: [String] = []
        if let days = rule.infrequentAccessAfterDays { parts.append(String(localized: "Infrequent Access after \(days) days")) }
        if let days = rule.deleteAfterDays { parts.append(String(localized: "Delete after \(days) days")) }
        if let days = rule.abortMultipartAfterDays { parts.append(String(localized: "Abort uploads after \(days) days")) }
        if let date = rule.infrequentAccessOnDate {
            parts.append(String(localized: "Infrequent Access on \(date.formatted(date: .abbreviated, time: .omitted))"))
        }
        if let date = rule.deleteOnDate {
            parts.append(String(localized: "Delete on \(date.formatted(date: .abbreviated, time: .omitted))"))
        }
        return parts.joined(separator: " · ")
    }
}

extension PlanAwareErrorSection {
    /// Inline error row for use inside an existing Section.
    struct Row: View {
        let message: String

        var body: some View {
            if PlanErrorTranslator.isPlanRestriction(message) {
                PlanRestrictionContent(message: message)
            } else {
                Label {
                    Text(verbatim: message).font(.caption)
                } icon: {
                    Image(systemName: AppSymbol.warning)
                }
                .foregroundStyle(StatusTone.error.textColor)
            }
        }
    }
}

// MARK: - R2LifecycleRuleSheet

struct R2LifecycleRuleSheet: View {
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject var viewModel: R2BucketSettingsViewModel
    let index: Int?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: R2LifecycleRuleDraft
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(viewModel: R2BucketSettingsViewModel, index: Int?) {
        self.viewModel = viewModel
        self.index = index
        if let index, viewModel.lifecycleRules.indices.contains(index) {
            _draft = State(initialValue: viewModel.lifecycleRules[index])
        } else {
            _draft = State(initialValue: R2LifecycleRuleDraft(deleteAfterDays: 30))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Rule Name", icon: AppSymbol.edit, text: $draft.id, isTechnical: true)
                    LabeledFormField(title: "Prefix", icon: AppSymbol.filter, text: $draft.prefix, isTechnical: true)
                    FeatureToggleRow(title: "Enable", icon: AppSymbol.history, settingId: nil, isOn: draft.enabled) {
                        draft.enabled = $0
                    }
                } footer: {
                    FeatureFooter(text: "Leave the prefix empty to apply the rule to all objects.")
                }
                Section {
                    actionRow("Move to Infrequent Access", days: $draft.infrequentAccessAfterDays,
                              date: $draft.infrequentAccessOnDate, defaultDays: 30)
                    actionRow("Delete Objects", days: $draft.deleteAfterDays, date: $draft.deleteOnDate, defaultDays: 90)
                    dayRow("Abort Incomplete Multipart Uploads", days: $draft.abortMultipartAfterDays, defaultDays: 7)
                } header: {
                    Text("Actions")
                } footer: {
                    FeatureFooter(
                        text: """
                        Days are counted from when each object was uploaded. A date applies to every \
                        matching object on that day (UTC). Aborting uploads only supports days.
                        """
                    )
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(index == nil ? "Add Lifecycle Rule" : "Edit Lifecycle Rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                    }
                }
            }
        }
    }

    private enum ConditionKind: Hashable { case days, date }

    /// Action that accepts either an Age (days) or a Date condition.
    private func actionRow(_ title: LocalizedStringKey, days: Binding<Int?>, date: Binding<Date?>, defaultDays: Int) -> some View {
        let isOn = days.wrappedValue != nil || date.wrappedValue != nil
        let kind: ConditionKind = date.wrappedValue != nil ? .date : .days
        return VStack(alignment: .leading, spacing: 6) {
            FeatureToggleRow(title: title, icon: AppSymbol.clock, settingId: nil, isOn: isOn) { on in
                days.wrappedValue = on ? defaultDays : nil
                date.wrappedValue = nil
            }
            if isOn {
                Picker("Condition", selection: Binding(
                    get: { kind },
                    set: { newKind in
                        switch newKind {
                        case .days:
                            date.wrappedValue = nil
                            days.wrappedValue = days.wrappedValue ?? defaultDays
                        case .date:
                            days.wrappedValue = nil
                            date.wrappedValue = date.wrappedValue
                                ?? Calendar.current.date(byAdding: .day, value: defaultDays, to: Date())
                        }
                    }
                )) {
                    Text("After Days").tag(ConditionKind.days)
                    Text("On Date").tag(ConditionKind.date)
                }
                .pickerStyle(.segmented)
                if let value = days.wrappedValue {
                    Stepper(value: Binding(get: { value }, set: { days.wrappedValue = $0 }), in: 1 ... 3650) {
                        LabeledContent {
                            Text("\(value) days")
                                .foregroundStyle(themeAccent)
                                .monospacedDigit()
                        } label: {
                            FeatureRowLabel(title: "After Days", icon: AppSymbol.calendar)
                        }
                    }
                    .tint(themeAccent)
                } else if let value = date.wrappedValue {
                    DatePicker(
                        selection: Binding(get: { value }, set: { date.wrappedValue = $0 }),
                        displayedComponents: .date
                    ) {
                        FeatureRowLabel(title: "Date", icon: AppSymbol.calendar)
                    }
                }
            }
        }
    }

    private func dayRow(_ title: LocalizedStringKey, days: Binding<Int?>, defaultDays: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FeatureToggleRow(title: title, icon: AppSymbol.clock, settingId: nil, isOn: days.wrappedValue != nil) {
                days.wrappedValue = $0 ? defaultDays : nil
            }
            if let value = days.wrappedValue {
                Stepper(value: Binding(get: { value }, set: { days.wrappedValue = $0 }), in: 1 ... 3650) {
                    LabeledContent {
                        Text("\(value) days")
                            .foregroundStyle(themeAccent)
                            .monospacedDigit()
                    } label: {
                        FeatureRowLabel(title: "After Days", icon: AppSymbol.calendar)
                    }
                }
                .tint(themeAccent)
            }
        }
    }

    private func save() async {
        if let message = draft.validationError {
            errorMessage = message
            return
        }
        isSaving = true
        errorMessage = await viewModel.saveLifecycleRule(draft, replacing: index)
        isSaving = false
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Lifecycle Rule Saved")
            dismiss()
        }
    }
}

// MARK: - R2AttachDomainSheet

struct R2AttachDomainSheet: View {
    @ObservedObject var viewModel: R2BucketSettingsViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var draft = R2CustomDomainDraft()
    @State private var zones: [Zone] = []
    @State private var isLoadingZones = true
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isLoadingZones {
                        ToolLoadingRow(message: "Loading…")
                    } else if zones.isEmpty {
                        InlineEmptyRow("No domains found in this account.")
                    } else {
                        Picker(selection: Binding(
                            get: { draft.zoneId },
                            set: { newId in
                                draft.zoneId = newId
                                draft.zoneName = zones.first { $0.id == newId }?.name ?? ""
                            }
                        )) {
                            Text("Choose…").tag("")
                            ForEach(zones) { zone in
                                Text(verbatim: zone.name).tag(zone.id)
                            }
                        } label: {
                            FeatureRowLabel(title: "Domain", icon: AppSymbol.domain)
                        }
                        .selectableMenuValue()
                    }
                    LabeledFormField(title: "Subdomain", text: $draft.subdomain, prompt: "files", isTechnical: true)
                    if !draft.zoneName.isEmpty {
                        LabeledValueRow(title: "Hostname", value: draft.hostname, isTechnical: true)
                    }
                } footer: {
                    FeatureFooter(
                        text: "The domain must be an active zone in the same account as this bucket. Cloudflare creates the DNS record and certificate."
                    )
                }
                Section {
                    FeatureToggleRow(title: "Allow Public Access", icon: AppSymbol.domain, settingId: nil, isOn: draft.enabled) {
                        draft.enabled = $0
                    }
                    Picker(selection: $draft.minTLS) {
                        ForEach(R2CustomDomainDraft.tlsVersions, id: \.self) { Text(verbatim: "TLS \($0)").tag($0) }
                    } label: {
                        FeatureRowLabel(title: "Minimum TLS Version", icon: AppSymbol.lock)
                    }
                    .selectableMenuValue()
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Connect Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Connect") { Task { await save() } }
                    }
                }
            }
            .task {
                zones = await viewModel.loadAccountZones()
                isLoadingZones = false
            }
        }
    }

    private func save() async {
        if let message = draft.validationError {
            errorMessage = message
            return
        }
        isSaving = true
        errorMessage = await viewModel.attachCustomDomain(draft)
        isSaving = false
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Custom Domain Connected")
            dismiss()
        }
    }
}

// MARK: - R2EditDomainSheet

struct R2EditDomainSheet: View {
    @ObservedObject var viewModel: R2BucketSettingsViewModel
    let domain: R2CustomDomain

    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var minTLS: String
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(viewModel: R2BucketSettingsViewModel, domain: R2CustomDomain) {
        self.viewModel = viewModel
        self.domain = domain
        _enabled = State(initialValue: domain.enabled ?? true)
        _minTLS = State(initialValue: domain.minTLS ?? "1.0")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledValueRow(title: "Hostname", value: domain.domain, isTechnical: true)
                    FeatureToggleRow(title: "Allow Public Access", icon: AppSymbol.domain, settingId: nil, isOn: enabled) {
                        enabled = $0
                    }
                    Picker(selection: $minTLS) {
                        ForEach(R2CustomDomainDraft.tlsVersions, id: \.self) { Text(verbatim: "TLS \($0)").tag($0) }
                    } label: {
                        FeatureRowLabel(title: "Minimum TLS Version", icon: AppSymbol.lock)
                    }
                    .selectableMenuValue()
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .navigationTitle("Edit Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                    }
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = await viewModel.updateCustomDomain(domain: domain.domain, enabled: enabled, minTLS: minTLS)
        isSaving = false
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Custom Domain Updated")
            dismiss()
        }
    }
}
