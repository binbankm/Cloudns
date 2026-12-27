import SwiftUI

// MARK: - PagesDeploymentDetailView

// Apple HIG Compliant Pages Deployment Inspector & Build Terminal Logs

struct PagesDeploymentDetailView: View {
    let accountId: String
    let projectName: String
    let deployment: PagesDeployment
    @ObservedObject var parentViewModel: PagesProjectDetailViewModel

    @StateObject private var viewModel: PagesDeploymentDetailViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showingRollbackAlert = false
    @State private var showingDeleteAlert = false
    @State private var isActionRunning = false

    init(accountId: String, projectName: String, deployment: PagesDeployment, parentViewModel: PagesProjectDetailViewModel) {
        self.accountId = accountId
        self.projectName = projectName
        self.deployment = deployment
        self.parentViewModel = parentViewModel
        _viewModel = StateObject(wrappedValue: PagesDeploymentDetailViewModel(accountId: accountId, projectName: projectName, deployment: deployment))
    }

    var isSuccess: Bool { deployment.latestStage?.status?.lowercased() == "success" }

    private var statusTone: StatusTone {
        switch deployment.latestStage?.status?.lowercased() {
        case "success": return .success
        case "failure", "failed": return .error
        case "canceled", "cancelled", "skipped": return .inactive
        default: return .warning
        }
    }

    private var headerBadges: [HeaderBadge] {
        var badges: [HeaderBadge] = []
        if let status = deployment.latestStage?.status, !status.isEmpty {
            badges.append(
                HeaderBadge(
                    verbatim: APIValueLabel.string(status),
                    style: .status(statusTone)
                )
            )
        } else {
            // No stage status returned: unknown, never guessed as pending.
            badges.append(HeaderBadge("Unknown", style: .neutral))
        }
        if let env = deployment.environment {
            badges.append(
                HeaderBadge(
                    LocalizedStringKey(env.capitalized),
                    style: env.lowercased() == "production" ? .accent : .neutral
                )
            )
        }
        return badges
    }

    private var hasOverviewRows: Bool {
        deployment.deploymentTrigger?.metadata?.branch != nil
            || deployment.deploymentTrigger?.metadata?.commitHash != nil
            || !(deployment.deploymentTrigger?.metadata?.commitMessage ?? "").isEmpty
            || deployment.url.flatMap { URL(string: $0) } != nil
    }

    var body: some View {
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.pages,
                title: projectName,
                badges: headerBadges
            )

            // MARK: - Overview

            if hasOverviewRows {
                UnifiedCardSection(title: "Deployment Overview") {
                    UnifiedCardGroup {
                        if let branch = deployment.deploymentTrigger?.metadata?.branch {
                            LabeledValueRow(title: "Branch", value: branch, isTechnical: true)
                        }

                        if let hash = deployment.deploymentTrigger?.metadata?.commitHash {
                            if deployment.deploymentTrigger?.metadata?.branch != nil {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Commit", value: hash, isTechnical: true)
                        }

                        if let msg = deployment.deploymentTrigger?.metadata?.commitMessage, !msg.isEmpty {
                            if deployment.deploymentTrigger?.metadata?.branch != nil
                                || deployment.deploymentTrigger?.metadata?.commitHash != nil {
                                UnifiedCardDivider()
                            }
                            DeveloperStackedValueRow(title: "Commit Message", value: msg, isTechnical: false)
                        }

                        if let urlStr = deployment.url, let url = URL(string: urlStr) {
                            if deployment.deploymentTrigger?.metadata?.branch != nil
                                || deployment.deploymentTrigger?.metadata?.commitHash != nil
                                || !(deployment.deploymentTrigger?.metadata?.commitMessage ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            DeveloperStackedValueRow(title: "Preview URL", value: urlStr, copyToast: "Preview URL Copied")
                            UnifiedCardDivider()
                            FeatureExternalLinkRow(title: "Open Preview in Safari", icon: AppSymbol.externalLink, url: url)
                        }
                    }
                }
            }

            // MARK: - Actions

            UnifiedCardSection(title: "Actions") {
                UnifiedCardGroup {
                    FeatureButtonRow(
                        title: "Rollback / Promote to Production", icon: AppSymbol.rollback,
                        trailing: { if isActionRunning { ProgressView() } }
                    ) {
                        showingRollbackAlert = true
                    }
                    .disabled(isActionRunning || !isSuccess)
                    UnifiedCardDivider()

                    FeatureButtonRow(
                        title: "Retry Deployment", icon: AppSymbol.refresh,
                        trailing: { if isActionRunning { ProgressView() } }
                    ) {
                        Task {
                            isActionRunning = true
                            do {
                                try await parentViewModel.retryDeployment(id: deployment.id)
                                ToastManager.shared.showSuccess("Deployment Retried")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                ToastManager.shared.showError("Failed to Retry Deployment")
                                HapticManager.notification(.error)
                            }
                            isActionRunning = false
                        }
                    }
                    .disabled(isActionRunning)
                    UnifiedCardDivider()

                    FeatureDestructiveRow(title: "Delete Deployment", icon: AppSymbol.delete, isRunning: isActionRunning) {
                        showingDeleteAlert = true
                    }
                }
            }

            // MARK: - Build Logs Section

            UnifiedCardSection(
                title: Text("Build & Execution Output"),
                trailing: {
                    if !viewModel.logs.isEmpty {
                        Text("\(viewModel.logs.count) lines")
                            .font(DesignTokens.Typography.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                },
                content: {
                    terminalLogsCard
                },
                footer: {
                    FeatureFooter(text: "Inspect real-time build stages, package installations, and Pages Functions compilation logs.")
                }
            )
        }
        .keyboardDismissible()
        .navigationTitle("Deployment Details")
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task {
            await viewModel.fetchLogs()
        }
        .confirmationDialog("Rollback to this Deployment?", isPresented: $showingRollbackAlert, titleVisibility: .visible) {
            Button("Rollback", role: .destructive) {
                Task {
                    isActionRunning = true
                    do {
                        try await parentViewModel.rollbackDeployment(id: deployment.id)
                        ToastManager.shared.showSuccess("Rolled Back to Deployment")
                        HapticManager.notification(.success)
                        dismiss()
                    } catch {
                        ToastManager.shared.showError("Failed to Roll Back")
                        HapticManager.notification(.error)
                    }
                    isActionRunning = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will immediately switch your production Pages traffic to this historical deployment build.")
        }
        .confirmationDialog("Delete Deployment?", isPresented: $showingDeleteAlert, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    isActionRunning = true
                    do {
                        try await parentViewModel.deleteDeployment(id: deployment.id)
                        ToastManager.shared.showSuccess("Deployment Deleted")
                        HapticManager.notification(.success)
                        dismiss()
                    } catch {
                        ToastManager.shared.showError("Failed to Delete")
                        HapticManager.notification(.error)
                    }
                    isActionRunning = false
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete this deployment? This action cannot be undone.")
        }
    }

    // MARK: - Contained Terminal Logs Card

    @State private var logSearchQuery: String = ""

    private var filteredLogs: [(number: Int, log: PagesDeploymentLog)] {
        let numbered = viewModel.logs.enumerated().map { (number: $0.offset + 1, log: $0.element) }
        if logSearchQuery.isEmpty { return numbered }
        return numbered.filter { $0.log.line.localizedStandardContains(logSearchQuery) }
    }

    private var allLogsString: String {
        viewModel.logs.map(\.line).joined(separator: "\n")
    }

    @ViewBuilder
    private var terminalLogsCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.none) {
            // Search / Filter sub-bar (if logs exist)
            if !viewModel.logs.isEmpty {
                HStack(spacing: DesignTokens.Spacing.grid) {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: AppSymbol.search)
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)

                        TextField("Filter build logs…", text: $logSearchQuery)
                            .font(DesignTokens.Typography.subheadline)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        if !logSearchQuery.isEmpty {
                            Button {
                                logSearchQuery = ""
                            } label: {
                                Image(systemName: AppSymbol.clearText)
                                    .font(DesignTokens.Typography.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                            .accessibilityLabel(Text("Clear"))
                        }
                    }
                    .padding(.horizontal, DesignTokens.Spacing.lg)
                    .frame(minHeight: DesignTokens.Touch.minimum)
                    .background(Color(uiColor: .tertiarySystemFill))
                    .clipShape(Capsule())

                    Button {
                        copyToClipboard(allLogsString, toast: "All Logs Copied")
                    } label: {
                        Image(systemName: AppSymbol.copy)
                            .font(DesignTokens.Typography.body)
                            .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("Copy"))
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                .padding(.vertical, DesignTokens.Spacing.grid)

                Divider()
            }

            // Vertically scrollable console with natural text wrapping
            if viewModel.isLoadingLogs {
                ToolLoadingRow(message: "Loading build logs from Cloudflare edge…")
                    .padding(DesignTokens.Spacing.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if viewModel.logs.isEmpty, let errorMessage = viewModel.errorMessage {
                // A failed fetch is not "no logs recorded".
                NativeErrorStateView(message: LocalizedStringKey(errorMessage)) {
                    Task { await viewModel.fetchLogs() }
                }
                .frame(height: DesignTokens.Layout.chartHeight)
            } else if viewModel.logs.isEmpty {
                InlineEmptyRow("No logs recorded for this deployment.")
                    .padding(DesignTokens.Spacing.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if filteredLogs.isEmpty && !logSearchQuery.isEmpty {
                InlineEmptyRow("No log lines matching '\(logSearchQuery)'")
                    .padding(DesignTokens.Spacing.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                        ForEach(filteredLogs, id: \.log.id) { entry in
                            HStack(alignment: .top, spacing: DesignTokens.Spacing.md) {
                                Text("\(entry.number)")
                                    .font(DesignTokens.Typography.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: DesignTokens.Icon.column, alignment: .trailing)
                                    .accessibilityHidden(true)

                                Text(entry.log.line)
                                    .font(DesignTokens.Typography.caption.monospaced())
                                    .foregroundStyle(logColor(entry.log.line))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(DesignTokens.Spacing.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: DesignTokens.Layout.logPaneHeight)
                .textSelection(.enabled)
            }
        }
        .adaptiveCardSurface()
    }

    private func logColor(_ line: String) -> Color {
        let lower = line.lowercased()
        if lower.contains("error") || lower.contains("failed") || lower.contains("fatal") || lower.contains("exception") {
            return StatusTone.error.textColor
        } else if lower.contains("warn") {
            return StatusTone.warning.textColor
        } else if lower.contains("success") || lower.contains("complete") || lower.contains("published") || lower.contains("ready") {
            return StatusTone.success.textColor
        }
        // Informational lines stay in the primary text color; blue is not a status.
        return .primary
    }
}
