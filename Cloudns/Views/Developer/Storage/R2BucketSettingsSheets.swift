import SwiftUI

// MARK: - R2 lifecycle section (Phase 3b)

struct R2LifecycleSection: View {
    @ObservedObject var viewModel: R2BucketSettingsViewModel
    @Binding var editingIndex: Int?
    @Binding var showingEditor: Bool

    @State private var indexToDelete: Int?
    @State private var showingDeleteConfirm = false

    var body: some View {
        UnifiedCardSection(
            title: Text("Lifecycle Rules (\(viewModel.lifecycleRules.count))"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    if let error = viewModel.lifecycleError {
                        PlanAwareErrorSection.Row(message: error)
                    } else if viewModel.lifecycleRules.isEmpty {
                        InlineEmptyRow("No lifecycle rules configured.")
                            .unifiedCardRow()
                    } else {
                        ForEach(Array(viewModel.lifecycleRules.enumerated()), id: \.offset) { index, rule in
                            row(rule, index: index)
                            if index < viewModel.lifecycleRules.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add Lifecycle Rule", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        editingIndex = nil
                        showingEditor = true
                    }
                    .disabled(viewModel.lifecycleError != nil)
                }
            },
            footer: {
                FeatureFooter(
                    text: "Automatically delete objects, abort incomplete multipart uploads, or move objects to Infrequent Access after a number of days."
                )
            }
        )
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
        let summary = summary(rule)
        // The switch sits at the trailing edge like every other toggle row;
        // as IconListRow trailing content it landed next to the title.
        return HStack(spacing: DesignTokens.Spacing.md) {
            IconListRow(
                title: Text(verbatim: rule.id),
                subtitle: Text(
                    verbatim: (rule.prefix.isEmpty
                        ? String(localized: "All objects")
                        : String(localized: "Prefix: \(rule.prefix)"))
                        + (summary.isEmpty ? "" : "\n" + summary)
                ),
                systemImage: AppSymbol.history,
                isActive: rule.enabled
            )
            Toggle("Enable", isOn: Binding(
                get: { rule.enabled },
                set: { newValue in Task { await viewModel.toggleLifecycleRule(at: index, enabled: newValue) } }
            ))
            .labelsHidden()
        }
        // Tap edits, the trailing switch toggles: both stay reachable, and the
        // same actions are in the context menu for discoverability.
        .unifiedCardRow()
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
        .accessibilityAction(named: Text("Delete")) {
            indexToDelete = index
            showingDeleteConfirm = true
            HapticManager.impact(.medium)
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
            Group {
                if PlanErrorTranslator.isPlanRestriction(message) {
                    PlanRestrictionContent(message: message)
                } else {
                    // Same folded presentation as the section form: a long
                    // English Cloudflare message becomes a localized summary
                    // with the original under "Details", not a wall of text.
                    HStack(alignment: .top, spacing: DesignTokens.Spacing.md) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                            .accessibilityHidden(true)
                        ErrorMessageText(message, font: .caption, alignment: .leading)
                    }
                }
            }
            .unifiedCardRow()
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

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
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Rule Name", icon: AppSymbol.edit, text: $draft.id, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(title: "Prefix", icon: AppSymbol.filter, text: $draft.prefix, isTechnical: true)
                        UnifiedCardDivider()
                        FeatureToggleRow(title: "Enable", icon: AppSymbol.history, settingId: nil, isOn: draft.enabled) {
                            draft.enabled = $0
                        }
                    }
                } footer: {
                    FeatureFooter(text: "Leave the prefix empty to apply the rule to all objects.")
                }
                UnifiedCardSection(
                    title: Text("Actions"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            actionRow("Move to Infrequent Access", days: $draft.infrequentAccessAfterDays,
                                      date: $draft.infrequentAccessOnDate, defaultDays: 30)
                            UnifiedCardDivider()
                            actionRow("Delete Objects", days: $draft.deleteAfterDays, date: $draft.deleteOnDate, defaultDays: 90)
                            UnifiedCardDivider()
                            dayRow("Abort Incomplete Multipart Uploads", days: $draft.abortMultipartAfterDays, defaultDays: 7)
                        }
                    },
                    footer: {
                        FeatureFooter(
                            text: """
                            Days are counted from when each object was uploaded. A date applies to every \
                            matching object on that day (UTC). Aborting uploads only supports days.
                            """
                        )
                    }
                )
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(index == nil ? "Add Lifecycle Rule" : "Edit Lifecycle Rule")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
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
        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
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
                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                if let value = days.wrappedValue {
                    dayStepper(value: value, days: days)
                } else if let value = date.wrappedValue {
                    DatePicker(
                        selection: Binding(get: { value }, set: { date.wrappedValue = $0 }),
                        displayedComponents: .date
                    ) {
                        FeatureRowLabel(title: "Date", icon: AppSymbol.calendar)
                    }
                    .unifiedCardRow()
                }
            }
        }
    }

    private func dayRow(_ title: LocalizedStringKey, days: Binding<Int?>, defaultDays: Int) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            FeatureToggleRow(title: title, icon: AppSymbol.clock, settingId: nil, isOn: days.wrappedValue != nil) {
                days.wrappedValue = $0 ? defaultDays : nil
            }
            if let value = days.wrappedValue {
                dayStepper(value: value, days: days)
            }
        }
    }

    private func dayStepper(value: Int, days: Binding<Int?>) -> some View {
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
        .unifiedCardRow()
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var zones: [Zone] = []
    @State private var isLoadingZones = true
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        if isLoadingZones {
                            ToolLoadingRow(message: "Loading…")
                        } else if zones.isEmpty {
                            InlineEmptyRow("No domains found in this account.")
                                .unifiedCardRow()
                        } else {
                            DropdownMenuRow(
                                title: "Domain", icon: AppSymbol.domain,
                                selection: draft.zoneId,
                                options: [FeatureOption(value: "", title: "Choose…")]
                                    + zones.map { FeatureOption(value: $0.id, verbatim: $0.name) }
                            ) { newId in
                                draft.zoneId = newId
                                draft.zoneName = zones.first { $0.id == newId }?.name ?? ""
                            }
                            .unifiedCardRow()
                        }
                        UnifiedCardDivider()
                        LabeledFormField(title: "Subdomain", text: $draft.subdomain, prompt: "files", isTechnical: true)
                        if !draft.zoneName.isEmpty {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "Hostname", value: draft.hostname, isTechnical: true)
                        }
                    }
                } footer: {
                    FeatureFooter(
                        text: "The domain must be an active zone in the same account as this bucket. Cloudflare creates the DNS record and certificate."
                    )
                }
                UnifiedCardGroup {
                    FeatureToggleRow(title: "Allow Public Access", icon: AppSymbol.reveal, settingId: nil, isOn: draft.enabled) {
                        draft.enabled = $0
                    }
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Minimum TLS Version", icon: AppSymbol.lock,
                        selection: draft.minTLS,
                        options: R2CustomDomainDraft.tlsVersions.map {
                            FeatureOption(value: $0, verbatim: "TLS \($0)")
                        }
                    ) { draft.minTLS = $0 }
                        .unifiedCardRow()
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Connect Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Connect") { Task { await save() } }
                            .disabled(draft.zoneId.isEmpty)
                    }
                }
            }
            .task {
                do {
                    zones = try await viewModel.loadAccountZones()
                } catch {
                    errorMessage = error.localizedDescription
                }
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: enabled), String(describing: minTLS)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var minTLS: String
    @State private var errorMessage: String?
    @State private var isSaving = false

    init(viewModel: R2BucketSettingsViewModel, domain: R2CustomDomain) {
        self.viewModel = viewModel
        self.domain = domain
        // Unknown state defaults to off in the UI and is only sent when
        // the user actually changes it (see save()).
        _enabled = State(initialValue: domain.enabled ?? false)
        _minTLS = State(initialValue: domain.minTLS ?? "1.0")
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledValueRow(title: "Hostname", value: domain.domain, isTechnical: true)
                    UnifiedCardDivider()
                    FeatureToggleRow(title: "Allow Public Access", icon: AppSymbol.reveal, settingId: nil, isOn: enabled) {
                        enabled = $0
                    }
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Minimum TLS Version", icon: AppSymbol.lock,
                        selection: minTLS,
                        options: R2CustomDomainDraft.tlsVersions.map {
                            FeatureOption(value: $0, verbatim: "TLS \($0)")
                        }
                    ) { minTLS = $0 }
                        .unifiedCardRow()
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .navigationTitle("Edit Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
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
        // Send only what changed: an unreported enabled/minTLS must not be
        // overwritten with a guessed default (public access on, TLS 1.0).
        let enabledChange = enabled == (domain.enabled ?? false) ? nil : enabled
        let tlsChange = minTLS == (domain.minTLS ?? "1.0") ? nil : minTLS
        errorMessage = await viewModel.updateCustomDomain(
            domain: domain.domain, enabled: enabledChange, minTLS: tlsChange
        )
        isSaving = false
        if errorMessage == nil {
            ToastManager.shared.showSuccess("Custom Domain Updated")
            dismiss()
        }
    }
}
