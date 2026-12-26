import SwiftUI

// MARK: - Access application & policy editors (Phase 3b)

struct AccessAppEditSheet: View {
    let accountId: String
    let appId: String
    var onSaved: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var raw: JSONValue?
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
            Form {
                if raw == nil && errorMessage == nil {
                    Section { ToolLoadingRow(message: "Loading…") }
                } else {
                    Section {
                        LabeledFormField(title: "Application Name", text: $name)
                        LabeledFormField(
                            title: "Domain", text: $domain,
                            prompt: "app.example.com", keyboard: .URL, isTechnical: true
                        )
                    }
                    Section(
                        header: Text("Session"),
                        footer: FeatureFooter(
                            text: "Other settings (identity providers, CORS, destinations…) are kept unchanged."
                        )
                    ) {
                        Picker(selection: $sessionDuration) {
                            ForEach(Self.durations + (Self.durations.contains(sessionDuration) ? [] : [sessionDuration]), id: \.self) {
                                Text(Self.durationLabel($0)).tag($0)
                            }
                        } label: {
                            FeatureRowLabel(title: "Session Duration", icon: AppSymbol.clock)
                        }
                        .selectableMenuValue()
                        FeatureToggleRow(
                            title: "Show in App Launcher", icon: AppSymbol.appBadge,
                            settingId: nil, isOn: launcherVisible
                        ) {
                            launcherVisible = $0
                        }
                    }
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Application")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSaving)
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
            .interactiveDismissDisabled(isSaving)
            .task { await load() }
        }
    }

    private func load() async {
        guard raw == nil else { return }
        do {
            let value = try await AccessService.shared.getAccessAppRaw(accountId: accountId, appId: appId)
            raw = value
            name = value["name"]?.stringValue ?? ""
            domain = value["domain"]?.stringValue ?? ""
            sessionDuration = value["session_duration"]?.stringValue ?? "24h"
            launcherVisible = value["app_launcher_visible"]?.boolValue ?? true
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
    @State private var loaded = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !loaded {
                    Section { ToolLoadingRow(message: "Loading…") }
                } else {
                    if draft.isReusable {
                        Section {
                            ResourceNoticeRow(
                                text: draft.appCount.map {
                                    LocalizedStringKey("Reusable policy used by \($0) applications. Changes apply to all of them.")
                                } ?? LocalizedStringKey("Reusable policy. Changes apply to every application that uses it.")
                            )
                        }
                    }
                    Section {
                        LabeledFormField(title: "Policy Name", text: $draft.name)
                        Picker(selection: $draft.decision) {
                            Text("Allow").tag("allow")
                            Text("Block").tag("deny")
                            Text("Bypass").tag("bypass")
                            Text("Service Auth").tag("non_identity")
                        } label: {
                            FeatureRowLabel(title: "Action", icon: AppSymbol.shield)
                        }
                        .selectableMenuValue()
                        LabeledFormField(
                            title: "Session Duration (Optional)", text: $draft.sessionDuration,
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
                    Button("Cancel") { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .disabled(!loaded || isSaving || !draft.isValid)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .task { await load() }
        }
    }

    private func load() async {
        guard !loaded else { return }
        guard let policyId else {
            loaded = true
            return
        }
        do {
            draft = AccessPolicyDraft(raw: try await AccessService.shared.getAccessPolicyRaw(accountId: accountId, appId: appId, policyId: policyId))
        } catch {
            errorMessage = error.localizedDescription
        }
        loaded = true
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
        Section(header: Text(title)) {
            ForEach($rules) { $rule in
                Group {
                    if rule.kind == .other {
                        LabeledValueRow(
                            title: "Other selector (kept as is)", value: rule.value,
                            isTechnical: true
                        )
                    } else {
                        // One list row per rule: selector and its value stay grouped,
                        // with dividers only between rules.
                        VStack(alignment: .leading, spacing: 6) {
                            Picker(selection: $rule.kind) {
                                Text("Email").tag(AccessRuleDraft.Kind.email)
                                Text("Email Domain").tag(AccessRuleDraft.Kind.emailDomain)
                                Text("Everyone").tag(AccessRuleDraft.Kind.everyone)
                                Text("IP Range").tag(AccessRuleDraft.Kind.ip)
                                Text("Country").tag(AccessRuleDraft.Kind.country)
                            } label: {
                                FeatureRowLabel(title: "Selector", icon: AppSymbol.filter)
                            }
                            .selectableMenuValue()
                            if rule.kind != .everyone {
                                LabeledFormField(
                                    title: valueTitle(for: rule.kind), icon: valueIcon(for: rule.kind),
                                    text: $rule.value,
                                    prompt: placeholder(for: rule.kind), isTechnical: true
                                )
                            }
                        }
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    ConfirmDeleteSwipeButton { pendingDeletion.request(rule) }
                }
            }
            FeatureButtonRow(title: "Add Selector", icon: AppSymbol.add, trailing: { RowChevron() }) {
                rules.append(AccessRuleDraft(kind: .email))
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
