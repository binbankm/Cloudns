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

    var isSuccess: Bool { deployment.latestStage?.status == "success" }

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
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.pages,
                    title: projectName,
                    badges: headerBadges
                )
                .cardListRow()
            }

            // MARK: - Overview

            if hasOverviewRows {
                Section(header: Text("Deployment Overview")) {
                    if let branch = deployment.deploymentTrigger?.metadata?.branch {
                        LabeledValueRow(title: "Branch", value: branch, isTechnical: true)
                    }

                    if let hash = deployment.deploymentTrigger?.metadata?.commitHash {
                        LabeledValueRow(title: "Commit", value: String(hash.prefix(7)), isTechnical: true)
                    }

                    if let msg = deployment.deploymentTrigger?.metadata?.commitMessage, !msg.isEmpty {
                        LabeledValueRow(title: "Commit Message", value: msg)
                    }

                    if let urlStr = deployment.url, let url = URL(string: urlStr) {
                        ToolKeyValueRow(label: Text("Preview URL"), value: urlStr, toast: "Preview URL Copied")
                        FeatureExternalLinkRow(title: "Open Preview in Safari", icon: AppSymbol.externalLink, url: url)
                    }
                }
            }

            // MARK: - Actions

            Section(header: Text("Actions")) {
                FeatureButtonRow(
                    title: "Rollback / Promote to Production", icon: AppSymbol.rollback,
                    trailing: { if isActionRunning { ProgressView() } }
                ) {
                    showingRollbackAlert = true
                }
                .disabled(isActionRunning)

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

                FeatureDestructiveRow(title: "Delete Deployment", icon: AppSymbol.delete, isRunning: isActionRunning) {
                    showingDeleteAlert = true
                }
            }

            // MARK: - Build Logs Section

            Section(
                header: HStack {
                    Text("Build & Execution Output")
                    Spacer()
                    if !viewModel.logs.isEmpty {
                        Text("\(viewModel.logs.count) lines")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                },
                footer: FeatureFooter(text: "Inspect real-time build stages, package installations, and Pages Functions compilation logs.")
            ) {
                terminalLogsCard
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Deployment Details")
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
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

    private var filteredLogs: [PagesDeploymentLog] {
        if logSearchQuery.isEmpty { return viewModel.logs }
        return viewModel.logs.filter { $0.line.localizedStandardContains(logSearchQuery) }
    }

    private var allLogsString: String {
        viewModel.logs.map(\.line).joined(separator: "\n")
    }

    @ViewBuilder
    private var terminalLogsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Search / Filter sub-bar (if logs exist)
            if !viewModel.logs.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: AppSymbol.search)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    TextField("Filter build logs…", text: $logSearchQuery)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if !logSearchQuery.isEmpty {
                        Button {
                            logSearchQuery = ""
                        } label: {
                            Image(systemName: AppSymbol.clearText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel(Text("Clear"))
                    }

                    Button {
                        copyToClipboard(allLogsString, toast: "All Logs Copied")
                    } label: {
                        Label("Copy", systemImage: AppSymbol.copy)
                            .font(.caption2.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))

                Divider()
            }

            // Vertically scrollable console with natural text wrapping
            if viewModel.isLoadingLogs {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("Loading build logs from Cloudflare edge…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
            } else if viewModel.logs.isEmpty, let errorMessage = viewModel.errorMessage {
                // A failed fetch is not "no logs recorded".
                NativeErrorStateView(message: LocalizedStringKey(errorMessage)) {
                    Task { await viewModel.fetchLogs() }
                }
                .frame(height: 200)
            } else if viewModel.logs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: AppSymbol.noLogs)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("No logs recorded for this deployment.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            } else if filteredLogs.isEmpty && !logSearchQuery.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: AppSymbol.search)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("No log lines matching '\(logSearchQuery)'")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(filteredLogs.enumerated()), id: \.element.id) { idx, log in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, alignment: .trailing)

                                Text(log.line)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(logColor(log.line))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 280)
                .textSelection(.enabled)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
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
