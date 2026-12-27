import SwiftUI

// MARK: - WorkerTriggersView

// Apple HIG Compliant Cloudflare Worker Scheduled Cron Triggers

struct WorkerTriggersView: View {
    let accountId: String
    let scriptName: String

    @StateObject private var viewModel: WorkerTriggersViewModel
    @State private var showingAddCronSheet = false
    @State private var cronToDelete: WorkerSchedule?
    @State private var showingDeleteAlert = false

    init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerTriggersViewModel(accountId: accountId, scriptName: scriptName))
    }

    var body: some View {
        contentView
            .navigationTitle("Cron Triggers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddCronSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Add Cron Trigger")
                    .disabled(!viewModel.hasFetchedData || (viewModel.schedules.isEmpty && viewModel.errorMessage != nil))
                }
            }
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchSchedules()
                }
            }
            .sheet(isPresented: $showingAddCronSheet) {
                AddCronTriggerSheetView(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Delete Cron Trigger", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: cronToDelete) { cron in
                Button("Delete", role: .destructive) {
                    Task {
                        do {
                            try await viewModel.deleteSchedule(cron: cron.cron)
                            ToastManager.shared.showSuccess("Cron Trigger Deleted")
                            HapticManager.notification(.success)
                        } catch {
                            ToastManager.shared.showError("Failed to Delete Trigger")
                            HapticManager.notification(.error)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { cron in
                Text("Are you sure you want to delete trigger '\(cron.cron)'?")
            }
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchSchedules() }) {
            if viewModel.hasFetchedData, !viewModel.schedules.isEmpty, let errorMessage = viewModel.errorMessage {
                ErrorBanner(message: errorMessage)
            }
            if !viewModel.schedules.isEmpty {
                UnifiedCardSection(
                    title: Text("Scheduled Triggers (\(viewModel.schedules.count))"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            ForEach(Array(viewModel.schedules.enumerated()), id: \.element.id) { index, schedule in
                                cronRow(schedule)
                                    .unifiedCardRow()
                                    .contextMenu {
                                        Button {
                                            copyToClipboard(schedule.cron, toast: "Cron Expression Copied")
                                        } label: {
                                            Label("Copy Cron Expression", systemImage: AppSymbol.copy)
                                        }

                                        Divider()

                                        Button(role: .destructive) {
                                            cronToDelete = schedule
                                            showingDeleteAlert = true
                                            HapticManager.impact(.medium)
                                        } label: {
                                            Label("Delete Trigger", systemImage: AppSymbol.delete)
                                        }
                                    }
                                    .accessibilityAction(named: Text("Delete Trigger")) {
                                        cronToDelete = schedule
                                        showingDeleteAlert = true
                                        HapticManager.impact(.medium)
                                    }
                                if index < viewModel.schedules.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    },
                    footer: {
                        FeatureFooter(text: "Cloudflare evaluates Cron triggers in UTC.")
                    }
                )
            }
        }
        .listState(
            isLoading: viewModel.isLoading && !viewModel.hasFetchedData,
            loadingMessage: "Loading Triggers…",
            isEmpty: viewModel.hasFetchedData && viewModel.schedules.isEmpty,
            emptyTitle: "No Cron Triggers",
            emptySystemImage: AppSymbol.schedule,
            emptyDescription: "Run this Worker on a recurring schedule with Cron syntax.",
            emptyActionTitle: "Add Trigger",
            emptyAction: { showingAddCronSheet = true },
            errorMessage: (viewModel.hasFetchedData && viewModel.schedules.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchSchedules() } }
        )
    }

    @ViewBuilder
    private func cronRow(_ schedule: WorkerSchedule) -> some View {
        IconListRow(
            title: Text(verbatim: schedule.cron),
            subtitle: configuredText(schedule),
            systemImage: AppSymbol.schedule
        )
    }

    private func configuredText(_ schedule: WorkerSchedule) -> Text? {
        guard let modified = schedule.modifiedOn ?? schedule.createdOn,
              let date = DateFormatters.parseISO8601(modified) else { return nil }
        return Text("Configured: \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - AddCronTriggerSheetView (Inlined & Cohesive)

struct AddCronTriggerSheetView: View {
    @ObservedObject var viewModel: WorkerTriggersViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var cronExpression = "*/15 * * * *"

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: cronExpression) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isSaving = false
    @State private var errorMessage: String?

    private var trimmedExpression: String {
        cronExpression.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private var isValidExpression: Bool {
        trimmedExpression.split(separator: " ").count == 5
    }

    private var isDuplicate: Bool {
        viewModel.schedules.contains { $0.cron == trimmedExpression }
    }

    private let presets = [
        ("Every minute", "* * * * *"),
        ("Every 5 minutes", "*/5 * * * *"),
        ("Every 15 minutes", "*/15 * * * *"),
        ("Every hour", "0 * * * *"),
        ("Daily at midnight UTC", "0 0 * * *"),
        ("Weekly on Sunday", "0 0 * * 0")
    ]

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Cron Expression", text: $cronExpression,
                            prompt: "*/15 * * * *", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    if isDuplicate {
                        Text("This trigger already exists.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else if !trimmedExpression.isEmpty && !isValidExpression {
                        Text("Standard 5-segment cron format: minute hour day-of-month month day-of-week (UTC).")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: "Standard 5-segment cron format: minute hour day-of-month month day-of-week (UTC).")
                    }
                }

                UnifiedCardSection(title: "Common Presets") {
                    UnifiedCardGroup {
                        ForEach(Array(presets.enumerated()), id: \.offset) { index, preset in
                            SelectionOptionRow(
                                title: Text(LocalizedStringKey(preset.0)),
                                subtitle: Text(verbatim: preset.1),
                                systemImage: AppSymbol.schedule,
                                isSelected: trimmedExpression == preset.1
                            ) {
                                cronExpression = preset.1
                            }
                            .unifiedCardRow()
                            if index < presets.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Add Cron Trigger")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !isSaving else { return }
                        isSaving = true
                        errorMessage = nil
                        Task {
                            do {
                                try await viewModel.addSchedule(cron: trimmedExpression)
                                ToastManager.shared.showSuccess("Cron Trigger Added")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(!isValidExpression || isDuplicate || isSaving)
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
            .savingOverlay(isPresented: isSaving)
        }
    }
}
