import SwiftUI

// MARK: - Access application & policy editors (Phase 3b)

struct AccessAppEditSheet: View {
    let accountId: String
    let appId: String
    var onSaved: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var raw: JSONValue?

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: domain),
            String(describing: sessionDuration),
            String(describing: launcherVisible)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var name = ""
    @State private var domain = ""
    @State private var sessionDuration = "24h"
    @State private var launcherVisible = true
    @State private var isSaving = false
    @State private var errorMessage: String?

    static let durations = ["15m", "30m", "6h", "12h", "24h", "168h", "730h"]

    /// Human-readable label for a Cloudflare `session_duration` value; unknown values are shown as-is.
    static func durationLabel(_ value: String) -> LocalizedStringKey {
        switch value {
        case "15m": return "15 Minutes"
        case "30m": return "30 Minutes"
        case "1h": return "1 Hour"
        case "6h": return "6 Hours"
        case "12h": return "12 Hours"
        case "24h": return "24 Hours"
        case "168h": return "7 Days"
        case "720h", "730h": return "1 Month"
        default: return LocalizedStringKey(stringLiteral: value)
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if raw == nil && errorMessage == nil {
                    UnifiedCardGroup { ToolLoadingRow(message: "Loading…") }
                } else if raw == nil {
                    UnifiedCardGroup {
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await load() }
                        }
                    }
                } else {
                    UnifiedCardGroup {
                        // Stacked: a long application name or domain gets the
                        // full row width instead of truncating beside its label.
                        DeveloperStackedFormField(title: "Application Name", icon: AppSymbol.edit, text: $name)
                        UnifiedCardDivider()
                        DeveloperStackedFormField(
                            title: "Domain", icon: AppSymbol.network, text: $domain,
                            prompt: "app.example.com", keyboard: .URL, isTechnical: true
                        )
                    }
                    UnifiedCardSection(
                        title: Text("Session"),
                        trailing: { EmptyView() },
                        content: {
                            UnifiedCardGroup {
                                DropdownMenuRow(
                                    title: "Session Duration", icon: AppSymbol.clock,
                                    selection: sessionDuration,
                                    options: (Self.durations + (Self.durations.contains(sessionDuration) ? [] : [sessionDuration]))
                                        .map { FeatureOption(value: $0, title: Self.durationLabel($0)) }
                                ) { sessionDuration = $0 }
                                    .unifiedCardRow()
                                UnifiedCardDivider()
                                FeatureToggleRow(
                                    title: "Show in App Launcher", icon: AppSymbol.appLauncher,
                                    settingId: nil, isOn: launcherVisible
                                ) {
                                    launcherVisible = $0
                                }
                            }
                        },
                        footer: {
                            FeatureFooter(
                                text: "Other settings (identity providers, CORS, destinations…) are kept unchanged."
                            )
                        }
                    )
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Application")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(
                        raw == nil || isSaving
                            || name.trimmingCharacters(in: .whitespaces).isEmpty
                            || domain.trimmingCharacters(in: .whitespaces).isEmpty
                    )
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
        guard raw == nil else { return }
        errorMessage = nil
        do {
            let value = try await AccessService.shared.getAccessAppRaw(accountId: accountId, appId: appId)
            raw = value
            name = value["name"]?.stringValue ?? ""
            domain = value["domain"]?.stringValue ?? ""
            sessionDuration = value["session_duration"]?.stringValue ?? "24h"
            launcherVisible = value["app_launcher_visible"]?.boolValue ?? true
            initialDraftFingerprint = draftFingerprint
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        guard let raw else { return }
        isSaving = true
        errorMessage = nil
        let body = AccessAppEditPayload.build(raw: raw, name: name, domain: domain, sessionDuration: sessionDuration, appLauncherVisible: launcherVisible)
        Task {
            do {
                try await AccessService.shared.updateAccessApp(accountId: accountId, appId: appId, body: body)
                ToastManager.shared.showSuccess("Application Updated")
                onSaved(name.trimmingCharacters(in: .whitespaces), domain.trimmingCharacters(in: .whitespaces))
                dismiss()
            } catch {
                HapticManager.notification(.error)
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

struct AccessPolicyEditSheet: View {
    let accountId: String
    let appId: String
    /// nil → create a new policy.
    let policyId: String?
    var onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var draft = AccessPolicyDraft()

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
                    UnifiedCardGroup { ToolLoadingRow(message: "Loading…") }
                } else if !loaded {
                    UnifiedCardGroup {
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await load() }
                        }
                    }
                } else {
                    if draft.isReusable {
                        UnifiedCardGroup {
                            ResourceNoticeRow(
                                text: draft.appCount.map {
                                    LocalizedStringKey("Reusable policy used by \($0) applications. Changes apply to all of them.")
                                } ?? LocalizedStringKey("Reusable policy. Changes apply to every application that uses it.")
                            )
                            .unifiedCardRow()
                        }
                    }
                    UnifiedCardGroup {
                        // Stacked name/session: long values wrap at full width
                        // instead of truncating beside their labels.
                        DeveloperStackedFormField(title: "Policy Name", icon: AppSymbol.edit, text: $draft.name)
                        UnifiedCardDivider()
                        DropdownMenuRow(
                            title: "Action", icon: AppSymbol.shield,
                            selection: draft.decision,
                            options: [
                                FeatureOption(value: "allow", title: "Allow"),
                                FeatureOption(value: "deny", title: "Block"),
                                FeatureOption(value: "bypass", title: "Bypass"),
                                FeatureOption(value: "non_identity", title: "Service Auth")
                            ]
                        ) { draft.decision = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        DeveloperStackedFormField(
                            title: "Session Duration (Optional)", icon: AppSymbol.clock,
                            text: $draft.sessionDuration,
                            prompt: "24h", isTechnical: true
                        )
                    }
                    AccessRuleListSection(title: "Include (any of)", rules: $draft.include)
                    AccessRuleListSection(title: "Require (all of)", rules: $draft.require)
                    AccessRuleListSection(title: "Exclude (none of)", rules: $draft.exclude)
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(policyId == nil ? LocalizedStringKey("New Policy") : LocalizedStringKey("Edit Policy"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!loaded || isSaving || !draft.isValid)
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
        guard let policyId else {
            loaded = true
            return
        }
        errorMessage = nil
        do {
            draft = AccessPolicyDraft(raw: try await AccessService.shared.getAccessPolicyRaw(accountId: accountId, appId: appId, policyId: policyId))
            initialDraftFingerprint = draftFingerprint
            loaded = true
        } catch {
            // Stay unloaded: saving the blank draft would overwrite the
            // existing policy with empty rules.
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        let body = draft.payload()
        Task {
            do {
                if let policyId, draft.isReusable {
                    try await AccessService.shared.updateReusableAccessPolicy(accountId: accountId, policyId: policyId, body: draft.reusablePayload())
                } else if let policyId {
                    try await AccessService.shared.updateAccessPolicy(accountId: accountId, appId: appId, policyId: policyId, body: body)
                } else {
                    try await AccessService.shared.createAccessPolicy(accountId: accountId, appId: appId, body: body)
                }
                ToastManager.shared.showSuccess(policyId == nil ? LocalizedStringKey("Policy Created") : LocalizedStringKey("Policy Updated"))
                onSaved()
                dismiss()
            } catch {
                HapticManager.notification(.error)
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

private struct AccessRuleListSection: View {
    let title: LocalizedStringKey
    @Binding var rules: [AccessRuleDraft]
    @State private var pendingDeletion = PendingDeletion<AccessRuleDraft>()

    var body: some View {
        UnifiedCardSection(title: title) {
            UnifiedCardGroup {
                ForEach($rules) { $rule in
                    Group {
                        if rule.kind == .other {
                            DeveloperStackedValueRow(
                                title: "Other selector (kept as is)",
                                value: rule.value, isTechnical: true
                            )
                        } else {
                            // One list row per rule: selector and its value stay grouped,
                            // with dividers only between rules. The value is a
                            // stacked full-width field so a long email, domain
                            // or IP range is never truncated beside its label.
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
                                DropdownMenuRow(
                                    title: "Selector", icon: AppSymbol.filter,
                                    selection: rule.kind,
                                    options: [
                                        FeatureOption(value: AccessRuleDraft.Kind.email, title: "Email"),
                                        FeatureOption(value: AccessRuleDraft.Kind.emailDomain, title: "Email Domain"),
                                        FeatureOption(value: AccessRuleDraft.Kind.everyone, title: "Everyone"),
                                        FeatureOption(value: AccessRuleDraft.Kind.ip, title: "IP Range"),
                                        FeatureOption(value: AccessRuleDraft.Kind.country, title: "Country")
                                    ]
                                ) { newKind in
                                    if newKind != rule.kind { rule.value = "" }
                                    rule.kind = newKind
                                }
                                .unifiedCardRow()
                                if rule.kind != .everyone {
                                    DeveloperStackedFormField(
                                        title: valueTitle(for: rule.kind), icon: valueIcon(for: rule.kind),
                                        text: $rule.value,
                                        prompt: placeholder(for: rule.kind), isTechnical: true
                                    )
                                }
                            }
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            pendingDeletion.request(rule)
                        } label: {
                            Label("Delete", systemImage: AppSymbol.delete)
                        }
                    }
                    .accessibilityAction(named: Text("Delete")) {
                        pendingDeletion.request(rule)
                    }
                    UnifiedCardDivider()
                }
                FeatureButtonRow(title: "Add Selector", icon: AppSymbol.add, trailing: { RowChevron() }) {
                    rules.append(AccessRuleDraft(kind: .email))
                }
            }
        }
        .confirmationDialog(
            "Delete", isPresented: $pendingDeletion.isPresented,
            titleVisibility: .visible, presenting: pendingDeletion.item
        ) { rule in
            Button("Delete", role: .destructive) {
                _ = pendingDeletion.confirm()
                rules.removeAll { $0.id == rule.id }
            }
            Button("Cancel", role: .cancel) { pendingDeletion.cancel() }
        }
    }

    private func valueTitle(for kind: AccessRuleDraft.Kind) -> LocalizedStringKey {
        switch kind {
        case .email: return "Email"
        case .emailDomain: return "Email Domain"
        case .ip: return "IP Range"
        case .country: return "Country"
        default: return "Value"
        }
    }

    private func valueIcon(for kind: AccessRuleDraft.Kind) -> String {
        switch kind {
        case .email, .emailDomain: return AppSymbol.email
        case .ip: return AppSymbol.network
        case .country: return AppSymbol.location
        default: return AppSymbol.filter
        }
    }

    private func placeholder(for kind: AccessRuleDraft.Kind) -> String {
        switch kind {
        case .email: return "user@example.com"
        case .emailDomain: return "example.com"
        case .ip: return "192.0.2.0/24"
        case .country: return "US"
        default: return ""
        }
    }
}
