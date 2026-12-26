import SwiftUI

// MARK: - AccessAppDetailView

// Apple HIG Compliant Cloudflare Access Application Inspection & Assigned Policies

struct AccessAppDetailView: View {
    let accountId: String
    let app: AccessApp
    @State private var policies: [AccessPolicy] = []
    @State private var isLoadingPolicies = false
    @State private var errorMessage: String?
    @State private var displayName: String?
    @State private var displayDomain: String?
    @State private var showingEditApp = false
    @State private var policyEditor: PolicyEditorTarget?
    @State private var policyToDelete: AccessPolicy?
    @State private var resolvedAccountId = ""

    private struct PolicyEditorTarget: Identifiable {
        let policyId: String?
        var id: String { policyId ?? "new" }
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.access,
                    title: displayName ?? app.name,
                    subtitle: (displayDomain ?? app.domain).isEmpty ? nil : (displayDomain ?? app.domain),
                    badges: app.type.flatMap { $0.isEmpty ? nil : $0 }.map {
                        [HeaderBadge(verbatim: AccessAppTypeLabel.text(for: $0), style: .neutral)]
                    } ?? [HeaderBadge("Unknown", style: .neutral)]
                )
                .cardListRow()
            }

            if let aud = app.aud {
                Section("Application Details") {
                    LabeledValueRow(title: "Audience Tag (AUD)", value: aud, isTechnical: true)
                }
            }

            Section("Access Policies (\(policies.count))") {
                if let err = errorMessage, policies.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                            .accessibilityHidden(true)
                        ErrorMessageText(err, font: .caption, alignment: .leading)
                    }
                    FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                        Task { await fetchPolicies() }
                    }
                } else if policies.isEmpty && !isLoadingPolicies {
                    InlineEmptyRow("No policies assigned to this application.")
                } else {
                    ForEach(policies) { policy in
                        policyRow(policy)
                            .contentShape(Rectangle())
                            .onTapGesture { policyEditor = PolicyEditorTarget(policyId: policy.id) }
                            .contextMenu {
                                Button {
                                    policyEditor = PolicyEditorTarget(policyId: policy.id)
                                } label: {
                                    Label("Edit", systemImage: AppSymbol.edit)
                                }
                                Button {
                                    copyToClipboard(policy.name, toast: "Policy Name Copied")
                                } label: {
                                    Label("Copy Policy Name", systemImage: AppSymbol.copy)
                                }
                                Divider()
                                Button(role: .destructive) {
                                    policyToDelete = policy
                                } label: {
                                    Label("Delete Policy", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                ConfirmDeleteSwipeButton {
                                    policyToDelete = policy
                                }
                            }
                    }
                }
                FeatureButtonRow(title: "Add Policy", icon: AppSymbol.add, trailing: { RowChevron() }) {
                    policyEditor = PolicyEditorTarget(policyId: nil)
                }
                .disabled(resolvedAccountId.isEmpty)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEditApp = true }
                    .disabled(resolvedAccountId.isEmpty)
            }
        }
        .sheet(isPresented: $showingEditApp) {
            AccessAppEditSheet(accountId: resolvedAccountId, appId: app.id) { name, domain in
                displayName = name
                displayDomain = domain
            }
        }
        .sheet(item: $policyEditor) { target in
            AccessPolicyEditSheet(accountId: resolvedAccountId, appId: app.id, policyId: target.policyId) {
                Task { await fetchPolicies() }
            }
        }
        .confirmationDialog(
            "Delete Policy",
            isPresented: Binding(get: { policyToDelete != nil }, set: { if !$0 { policyToDelete = nil } }),
            titleVisibility: .visible,
            presenting: policyToDelete
        ) { policy in
            Button("Delete '\(policy.name)'", role: .destructive) {
                Task { await deletePolicy(policy) }
            }
            Button("Cancel", role: .cancel) { policyToDelete = nil }
        } message: { _ in
            Text("Users matched only by this policy will lose access. This cannot be undone.")
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: isLoadingPolicies && policies.isEmpty,
            loadingMessage: "Loading Policies…"
        )
        .navigationTitle(displayName ?? app.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await fetchPolicies()
        }
        .task {
            await fetchPolicies()
        }
    }

    @ViewBuilder
    private func policyRow(_ policy: AccessPolicy) -> some View {
        IconListRow(
            title: Text(verbatim: policy.name),
            subtitle: nil,
            systemImage: AppSymbol.access
        ) {
            HStack(spacing: 6) {
                APIValueLabel.text(policy.decision)
                    .capsuleBadge(decisionTone(policy.decision))
                if let prec = policy.precedence {
                    Text(verbatim: "#\(prec)").capsuleBadge(.neutral)
                }
            }
        }
    }

    private func decisionTone(_ decision: String) -> BadgeTone {
        switch decision.lowercased() {
        case "allow": return .success
        case "deny": return .error
        case "bypass": return .warning
        default: return .neutral
        }
    }

    private func fetchPolicies() async {
        isLoadingPolicies = true
        errorMessage = nil
        do {
            var targetId = self.accountId
            if targetId.isEmpty {
                targetId = await CloudflareAccountSelection.resolveAccountId()
            }
            resolvedAccountId = targetId
            guard !targetId.isEmpty else {
                self.errorMessage = String(
                    localized: "No Cloudflare account is selected. Choose an account and try again."
                )
                self.isLoadingPolicies = false
                return
            }
            self.policies = try await AccessService.shared.listAccessPolicies(accountId: targetId, appId: app.id)
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoadingPolicies = false
    }

    private func deletePolicy(_ policy: AccessPolicy) async {
        do {
            try await AccessService.shared.deleteAccessPolicy(accountId: resolvedAccountId, appId: app.id, policyId: policy.id)
            ToastManager.shared.showSuccess("Policy Deleted")
            policyToDelete = nil
            await fetchPolicies()
        } catch {
            policyToDelete = nil
            errorMessage = error.localizedDescription
            ToastManager.shared.showError(raw: error.localizedDescription)
        }
    }
}
