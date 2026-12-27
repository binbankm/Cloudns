import SwiftUI

// MARK: - Stacked long-value rows (platform tab)

//
// `LabeledFormField` / `LabeledValueRow` put the value on the trailing edge
// of the label's line, which is right for short values (names, ports, dates)
// but squeezes long ones — URLs, build commands, expressions, variable
// values, commit messages — into a truncated, horizontally scrolling tail.
// The two rows below are the platform tab's stacked form for those: label on
// its own line, value full-width underneath, same card padding, icon column
// and 44 pt minimum as every other row. Short values keep the labeled rows.

/// Edit field for a long value: label above, wrapping field below.
struct DeveloperStackedFormField: View {
    let title: Text
    var icon: String?
    /// Small trailing tag next to the label (a D1 column type, say).
    var badge: Text?
    @Binding var text: String
    var prompt: String = ""
    var keyboard: UIKeyboardType = .default
    var isTechnical = false
    var isSecure = false
    var autocapitalization: TextInputAutocapitalization?

    init(
        title: LocalizedStringKey,
        icon: String? = nil,
        badge: Text? = nil,
        text: Binding<String>,
        prompt: String = "",
        keyboard: UIKeyboardType = .default,
        isTechnical: Bool = false,
        isSecure: Bool = false,
        autocapitalization: TextInputAutocapitalization? = nil
    ) {
        self.title = Text(title)
        self.icon = icon
        self.badge = badge
        self._text = text
        self.prompt = prompt
        self.keyboard = keyboard
        self.isTechnical = isTechnical
        self.isSecure = isSecure
        self.autocapitalization = autocapitalization
    }

    /// Verbatim title, for user data used as a label (a D1 column name).
    init(
        verbatimTitle: String,
        icon: String? = nil,
        badge: Text? = nil,
        text: Binding<String>,
        prompt: String = "",
        keyboard: UIKeyboardType = .default,
        isTechnical: Bool = false,
        isSecure: Bool = false,
        autocapitalization: TextInputAutocapitalization? = nil
    ) {
        self.title = Text(verbatim: verbatimTitle)
        self.icon = icon
        self.badge = badge
        self._text = text
        self.prompt = prompt
        self.keyboard = keyboard
        self.isTechnical = isTechnical
        self.isSecure = isSecure
        self.autocapitalization = autocapitalization
    }

    private var resolvedAutocapitalization: TextInputAutocapitalization {
        autocapitalization ?? ((isTechnical || isSecure) ? .never : .sentences)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                if let icon {
                    ListRowIcon(icon: icon)
                }
                title
                    .font(DesignTokens.Typography.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DesignTokens.Spacing.md)
                if let badge {
                    badge.capsuleBadge(.neutral)
                }
            }
            Group {
                if isSecure {
                    SecureField(text: $text, prompt: Text(verbatim: prompt)) { title }
                } else {
                    TextField(text: $text, prompt: Text(verbatim: prompt), axis: .vertical) { title }
                        .lineLimit(1 ... 4)
                }
            }
            .keyboardType(keyboard)
            .font(isTechnical ? DesignTokens.Typography.body.monospaced() : DesignTokens.Typography.body)
            .textInputAutocapitalization(resolvedAutocapitalization)
            .autocorrectionDisabled(isTechnical || isSecure)
            // No filled inner box: the field sits directly in the card, so
            // the form does not read as a card inside a card.
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Touch.minimum, alignment: .leading)
        }
        .unifiedCardRow()
    }
}

/// Read-only long value: label above, value full-width underneath, with the
/// same copy button as `ToolCopyValueRow` when `copyToast` is given.
struct DeveloperStackedValueRow: View {
    let title: Text
    let value: String
    var isTechnical = true
    var copyToast: LocalizedStringKey?

    init(
        title: LocalizedStringKey,
        value: String,
        isTechnical: Bool = true,
        copyToast: LocalizedStringKey? = nil
    ) {
        self.title = Text(title)
        self.value = value
        self.isTechnical = isTechnical
        self.copyToast = copyToast
    }

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.md) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                title
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: value)
                    .font(isTechnical
                        ? DesignTokens.Typography.callout.monospaced()
                        : DesignTokens.Typography.body)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: DesignTokens.Spacing.md)
            if let copyToast {
                Button {
                    copyToClipboard(value, toast: copyToast)
                } label: {
                    Image(systemName: AppSymbol.copy)
                        .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                        .foregroundStyle(.tint)
                        .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Copy"))
            }
        }
        .unifiedCardRow()
        .contextMenu {
            if let copyToast {
                Button {
                    copyToClipboard(value, toast: copyToast)
                } label: {
                    Label("Copy", systemImage: AppSymbol.copy)
                }
            }
        }
    }
}

// MARK: - Hyperdrive & AI Gateway editors (Phase 3b)

struct HyperdriveEditSheet: View {
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject var viewModel: HyperdriveViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HyperdriveEditDraft

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false
    @State private var errorMessage: String?

    init(config: HyperdriveConfig, viewModel: HyperdriveViewModel) {
        self.viewModel = viewModel
        _draft = State(initialValue: HyperdriveEditDraft(config: config))
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Config Name", text: $draft.name, isTechnical: true)
                    }
                }
                UnifiedCardSection(title: "Origin Database") {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Host", text: $draft.host,
                            prompt: "db.example.com", keyboard: .URL, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Port", text: $draft.port,
                            prompt: "5432", keyboard: .numberPad, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(title: "Database Name", text: $draft.database, prompt: "app", isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(title: "User", text: $draft.user, prompt: "app_user", isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "New Password (optional)", text: $draft.newPassword,
                            isTechnical: true, isSecure: true
                        )
                    }
                } footer: {
                    FeatureFooter(
                        text: "Leave the password empty to keep the current one. Cloudflare never returns stored passwords."
                    )
                }
                UnifiedCardSection(title: "Query Caching") {
                    UnifiedCardGroup {
                        FeatureToggleRow(
                            title: "Disable Caching", icon: AppSymbol.cache,
                            settingId: nil, isOn: draft.cachingDisabled
                        ) {
                            draft.cachingDisabled = $0
                        }
                        if !draft.cachingDisabled {
                            UnifiedCardDivider()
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
                            .unifiedCardRow()
                            UnifiedCardDivider()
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
                            .unifiedCardRow()
                        }
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Hyperdrive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!draft.isValid || isSaving || draft.payload().objectValue?.isEmpty != false)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }

    private func save() {
        let body = draft.payload()
        guard body.objectValue?.isEmpty == false else { return }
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: draft) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var loaded = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if !loaded && errorMessage == nil {
                    UnifiedCardGroup {
                        ToolLoadingRow(message: "Loading…")
                    }
                } else if !loaded {
                    UnifiedCardGroup {
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await load() }
                        }
                    }
                } else {
                    UnifiedCardSection(title: "Logging") {
                        UnifiedCardGroup {
                            FeatureToggleRow(
                                title: "Collect Logs", icon: AppSymbol.auditLogs,
                                settingId: nil, isOn: draft.collectLogs
                            ) {
                                draft.collectLogs = $0
                            }
                        }
                    } footer: {
                        FeatureFooter(
                            text: "Other settings (DLP, guardrails, spend limits…) are kept unchanged."
                        )
                    }
                    UnifiedCardSection(title: "Caching") {
                        UnifiedCardGroup {
                            LabeledFormField(
                                title: "Cache TTL (seconds)", icon: AppSymbol.clock,
                                text: Binding(
                                    get: { String(draft.cacheTTL) },
                                    set: { draft.cacheTTL = max(0, Int($0.filter(\.isNumber)) ?? 0) }
                                ),
                                prompt: "0", keyboard: .numberPad, isTechnical: true
                            )
                            UnifiedCardDivider()
                            FeatureToggleRow(
                                title: "Invalidate cache on update", icon: AppSymbol.refresh,
                                settingId: nil, isOn: draft.cacheInvalidateOnUpdate
                            ) {
                                draft.cacheInvalidateOnUpdate = $0
                            }
                        }
                    } footer: {
                        FeatureFooter(
                            text: "Set the TTL to 0 to turn caching off."
                        )
                    }
                    UnifiedCardSection(title: "Rate Limiting") {
                        UnifiedCardGroup {
                            LabeledFormField(
                                title: "Requests", icon: AppSymbol.requests,
                                text: Binding(
                                    get: { String(draft.rateLimit) },
                                    set: { draft.rateLimit = max(0, Int($0.filter(\.isNumber)) ?? 0) }
                                ),
                                prompt: "0", keyboard: .numberPad, isTechnical: true
                            )
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Interval (seconds)", icon: AppSymbol.timer,
                                text: Binding(
                                    get: { String(draft.rateInterval) },
                                    set: { draft.rateInterval = max(0, Int($0.filter(\.isNumber)) ?? 0) }
                                ),
                                prompt: "0", keyboard: .numberPad, isTechnical: true
                            )
                            UnifiedCardDivider()
                            DropdownMenuRow(
                                title: "Technique", icon: AppSymbol.rateLimit,
                                selection: draft.rateTechnique,
                                options: [
                                    FeatureOption(value: "fixed", title: "Fixed Window"),
                                    FeatureOption(value: "sliding", title: "Sliding Window")
                                ] + (["fixed", "sliding"].contains(draft.rateTechnique)
                                    ? [] : [FeatureOption(value: draft.rateTechnique, verbatim: draft.rateTechnique)])
                            ) { draft.rateTechnique = $0 }
                                .unifiedCardRow()
                        }
                    } footer: {
                        FeatureFooter(
                            text: "Set the limit to 0 to turn rate limiting off."
                        )
                    }
                    UnifiedCardSection {
                        UnifiedCardGroup {
                            FeatureToggleRow(
                                title: "Require Authentication", icon: AppSymbol.lock,
                                settingId: nil, isOn: draft.authentication,
                                isReady: !draft.authenticationLocked
                            ) {
                                draft.authentication = $0
                            }
                        }
                    } footer: {
                        FeatureFooter(text: "Once enabled, authentication cannot be turned off.")
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Gateway")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!loaded || !draft.isValid || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard !loaded else { return }
        errorMessage = nil
        do {
            draft = AIGatewayEditDraft(raw: try await AIService.shared.getAIGatewayRaw(accountId: accountId, id: gatewayId))
            initialDraftFingerprint = draftFingerprint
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
