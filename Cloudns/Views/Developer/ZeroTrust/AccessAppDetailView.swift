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
        UnifiedCardPage(onRefresh: { await fetchPolicies() }) {
            ResourceHeaderCard(
                systemImage: AppSymbol.access,
                title: displayName ?? app.name,
                subtitle: (displayDomain ?? app.domain).isEmpty ? nil : (displayDomain ?? app.domain),
                badges: app.type.flatMap { $0.isEmpty ? nil : $0 }.map {
                    [HeaderBadge(verbatim: AccessAppTypeLabel.text(for: $0), style: .neutral)]
                } ?? [HeaderBadge("Unknown", style: .neutral)]
            )

            if let aud = app.aud {
                UnifiedCardSection(title: "Application Details") {
                    UnifiedCardGroup {
                        DeveloperStackedValueRow(title: "Audience Tag (AUD)", value: aud, copyToast: "Copied")
                    }
                }
            }

            UnifiedCardSection(title: "Access Policies (\(policies.count))") {
                UnifiedCardGroup {
                    if isLoadingPolicies && policies.isEmpty {
                        ToolLoadingRow(message: "Loading Policies…")
                    } else if let err = errorMessage, policies.isEmpty {
                        PlanAwareErrorSection.Row(message: err)
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                            Task { await fetchPolicies() }
                        }
                    } else if policies.isEmpty && !isLoadingPolicies {
                        InlineEmptyRow("No policies assigned to this application.")
                            .unifiedCardRow()
                    } else {
                        ForEach(Array(policies.enumerated()), id: \.element.id) { index, policy in
                            Button {
                                policyEditor = PolicyEditorTarget(policyId: policy.id)
                            } label: {
                                policyRow(policy)
                                    .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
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
                            .accessibilityAction(named: Text("Delete")) {
                                policyToDelete = policy
                            }
                            if index < policies.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Add Policy", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        policyEditor = PolicyEditorTarget(policyId: nil)
                    }
                    .disabled(resolvedAccountId.isEmpty || isLoadingPolicies)
                }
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
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $policyEditor) { target in
            AccessPolicyEditSheet(accountId: resolvedAccountId, appId: app.id, policyId: target.policyId) {
                Task { await fetchPolicies() }
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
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
        .navigationTitle("Access Application")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await fetchPolicies()
        }
    }

    @ViewBuilder
    private func policyRow(_ policy: AccessPolicy) -> some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            IconListRow(
                title: Text(verbatim: policy.name),
                subtitle: nil,
                systemImage: AppSymbol.access
            ) {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    APIValueLabel.text(policy.decision)
                        .capsuleBadge(decisionTone(policy.decision))
                    if let prec = policy.precedence {
                        Text(verbatim: "#\(prec)").capsuleBadge(.neutral)
                    }
                }
            }
            RowChevron()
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
