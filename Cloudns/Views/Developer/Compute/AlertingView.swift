import Foundation
import SwiftUI

// MARK: - AlertingView

// Apple HIG Compliant Cloudflare Notification Policies & Webhook Alerts

struct AlertingView: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    @StateObject private var viewModel: AlertingViewModel
    @State private var selectedTab = "policies"
    @State private var policyToDelete: AlertingPolicy?
    @State private var showingDeleteAlert = false
    @State private var editorTarget: PolicyEditorTarget?
    @State private var webhookTarget: WebhookEditorTarget?
    @State private var webhookToDelete: AlertingWebhookDestination?
    @State private var showingWebhookDeleteAlert = false

    /// Sheet item: `webhook == nil` creates a new destination.
    private struct WebhookEditorTarget: Identifiable {
        let id: String
        let webhook: AlertingWebhookDestination?
    }

    /// Sheet item: `policy == nil` creates a new policy.
    private struct PolicyEditorTarget: Identifiable {
        let id: String
        let policy: AlertingPolicy?
    }

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: AlertingViewModel(accountId: accountId))
    }

    private var currentTabIsEmpty: Bool {
        switch selectedTab {
        case "policies": return viewModel.policies.isEmpty
        case "webhooks": return viewModel.webhooks.isEmpty
        default: return viewModel.availableTypes.isEmpty
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Category", selection: $selectedTab) {
                Text("Active Policies").tag("policies")
                Text("Available Alerts").tag("available")
                Text("Webhooks").tag("webhooks")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, LayoutSpacing.page)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGroupedBackground))
            .onChange(of: selectedTab) { _ in
                HapticManager.selection()
            }

            contentList
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Notification Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if selectedTab == "policies" {
                    Button {
                        editorTarget = PolicyEditorTarget(id: "new", policy: nil)
                    } label: {
                        Label("New Policy", systemImage: AppSymbol.add)
                    }
                    .disabled(!viewModel.hasFetchedData)
                } else if selectedTab == "webhooks" {
                    Button {
                        webhookTarget = WebhookEditorTarget(id: "new", webhook: nil)
                    } label: {
                        Label("New Webhook", systemImage: AppSymbol.add)
                    }
                    .disabled(!viewModel.hasFetchedData)
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            AlertingPolicyEditorView(viewModel: viewModel, policy: target.policy)
        }
        .sheet(item: $webhookTarget) { target in
            AlertingWebhookEditorView(viewModel: viewModel, webhook: target.webhook)
        }
        .confirmationDialog(
            "Delete Webhook", isPresented: $showingWebhookDeleteAlert,
            titleVisibility: .visible, presenting: webhookToDelete
        ) { hook in
            Button("Delete '\(hook.name ?? hook.id)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteWebhook(id: hook.id) }) {
                        ToastManager.shared.showSuccess("Webhook Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { hook in
            Text("Are you sure you want to delete webhook '\(hook.name ?? hook.id)'? Notification policies using it will stop delivering to it.")
        }
        .confirmationDialog("Delete Policy", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: policyToDelete) { policy in
            Button("Delete '\(policy.displayName)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deletePolicy(id: policy.id) }) {
                        ToastManager.shared.showSuccess("Policy Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { policy in
            Text("Are you sure you want to delete notification policy '\(policy.displayName)'?")
        }
        .refreshable {
            await viewModel.fetchData()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchData()
            }
        }
    }

    @ViewBuilder
    private var contentList: some View {
        List {
            FeatureHintSection(summary: "Incident policies & webhook destinations")
            if selectedTab == "policies" {
                if !viewModel.policies.isEmpty {
                    Section(header: Text("Configured Policies (\(viewModel.policies.count))")) {
                        ForEach(viewModel.policies) { p in
                            policyRow(p)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editorTarget = PolicyEditorTarget(id: p.id, policy: p)
                                }
                                .contextMenu {
                                    Button {
                                        editorTarget = PolicyEditorTarget(id: p.id, policy: p)
                                    } label: {
                                        Label("Edit Policy", systemImage: AppSymbol.edit)
                                    }

                                    Button {
                                        Task { await viewModel.setEnabled(p, enabled: !p.isEnabled) }
                                    } label: {
                                        Label(
                                            p.isEnabled ? LocalizedStringKey("Disable") : LocalizedStringKey("Enable"),
                                            systemImage: p.isEnabled ? AppSymbol.pause : AppSymbol.resume
                                        )
                                    }

                                    Button {
                                        copyToClipboard(p.id, toast: "Policy ID Copied")
                                    } label: {
                                        Label("Copy Policy ID", systemImage: AppSymbol.copy)
                                    }

                                    Divider()

                                    Button(role: .destructive) {
                                        policyToDelete = p
                                        showingDeleteAlert = true
                                        HapticManager.impact(.medium)
                                    } label: {
                                        Label("Delete Policy", systemImage: AppSymbol.delete)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    ConfirmDeleteSwipeButton {
                                        policyToDelete = p
                                        showingDeleteAlert = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    Button {
                                        editorTarget = PolicyEditorTarget(id: p.id, policy: p)
                                    } label: {
                                        Label("Edit", systemImage: AppSymbol.edit)
                                    }
                                    .tint(themeAccent)
                                }
                        }
                    }
                }
            } else if selectedTab == "available" {
                Section(header: Text("Supported Alert Types (\(viewModel.availableTypes.count))")) {
                    ForEach(viewModel.availableTypes) { type in
                        IconListRow(
                            title: Text(verbatim: type.displayName ?? type.type),
                            subtitle: type.description.map { Text(verbatim: $0) },
                            systemImage: AppSymbol.notificationsOutline
                        )
                    }
                }
            } else {
                if !viewModel.webhooks.isEmpty {
                    Section(header: Text("Destinations & Webhooks (\(viewModel.webhooks.count))")) {
                        ForEach(viewModel.webhooks) { h in
                            webhookRow(h)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Notification Policies…",
            isEmpty: viewModel.hasFetchedData && (
                (selectedTab == "policies" && viewModel.policies.isEmpty) ||
                    (selectedTab == "webhooks" && viewModel.webhooks.isEmpty) ||
                    (selectedTab == "available" && viewModel.availableTypes.isEmpty)
            ),
            emptyTitle: selectedTab == "policies" ? "No Policies" : (selectedTab == "webhooks" ? "No Webhooks" : "No Alert Types"),
            emptySystemImage: selectedTab == "policies" ? AppSymbol.noAlertPolicies : AppSymbol.notificationsOutline,
            emptyDescription: selectedTab == "policies"
                ? "No notification policies configured in this account."
                : (selectedTab == "webhooks"
                    ? "No webhook destinations configured in this account."
                    : "No alert types are available for this account."),
            // Full-screen error only when the visible tab has nothing to show;
            // a failed refresh must not cover loaded data.
            errorMessage: currentTabIsEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchData() } }
        )
    }

    @ViewBuilder
    private func webhookRow(_ hook: AlertingWebhookDestination) -> some View {
        IconListRow(
            title: Text(verbatim: hook.name ?? hook.id),
            subtitle: hook.url.map { Text(verbatim: $0) },
            systemImage: AppSymbol.notifications
        ) {
            if let type = hook.type, !type.isEmpty {
                Text(verbatim: type).capsuleBadge(.neutral)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            webhookTarget = WebhookEditorTarget(id: hook.id, webhook: hook)
        }
        .contextMenu {
            Button {
                webhookTarget = WebhookEditorTarget(id: hook.id, webhook: hook)
            } label: {
                Label("Edit Webhook", systemImage: AppSymbol.edit)
            }
            if let url = hook.url {
                Button {
                    copyToClipboard(url, toast: "Webhook URL Copied")
                } label: {
                    Label("Copy Webhook URL", systemImage: AppSymbol.copy)
                }
            }
            Divider()
            Button(role: .destructive) {
                webhookToDelete = hook
                showingWebhookDeleteAlert = true
                HapticManager.impact(.medium)
            } label: {
                Label("Delete Webhook", systemImage: AppSymbol.delete)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ConfirmDeleteSwipeButton {
                webhookToDelete = hook
                showingWebhookDeleteAlert = true
                HapticManager.impact(.medium)
            }
        }
    }

    @ViewBuilder
    private func policyRow(_ p: AlertingPolicy) -> some View {
        IconListRow(
            title: Text(verbatim: p.displayName),
            subtitle: policyDescription(p),
            systemImage: AppSymbol.notifications,
            isActive: p.isEnabled
        ) {
            HStack(spacing: 6) {
                if let type = p.alertType, !type.isEmpty {
                    Text(verbatim: type).capsuleBadge(.neutral)
                }
                Text(p.isEnabled ? LocalizedStringKey("Active") : LocalizedStringKey("Disabled"))
                    .capsuleBadge(p.isEnabled ? .success : .neutral)
            }
        }
    }

    private func policyDescription(_ policy: AlertingPolicy) -> Text? {
        guard let desc = policy.description, !desc.isEmpty else { return nil }
        return Text(verbatim: desc)
    }
}
