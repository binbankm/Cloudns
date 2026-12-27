import SwiftUI

// MARK: - HealthCheckEditorSheet

struct HealthCheckEditorSheet: View {
    @ObservedObject var viewModel: HealthChecksViewModel
    let check: HealthCheck?
    let allRegionsBlocked: Bool
    let zoneId: String

    @Environment(\.dismiss) private var dismiss
    @State private var draft: HealthCheckDraft
    @State private var errorText: String?
    @State private var showingSaveConfirm = false
    @State private var isPreviewing = false
    @State private var previewOutcome: HealthCheckPreviewOutcome?
    @State private var previewError: String?
    @State private var showingDiscardConfirm = false
    private let initialDraft: HealthCheckDraft
    private var hasChanges: Bool { draft != initialDraft }

    init(viewModel: HealthChecksViewModel, check: HealthCheck?, allRegionsBlocked: Bool, zoneId: String) {
        self.viewModel = viewModel
        self.check = check
        self.allRegionsBlocked = allRegionsBlocked
        self.zoneId = zoneId
        let initial = check.map(HealthCheckDraft.init(check:)) ?? HealthCheckDraft()
        _draft = State(initialValue: initial)
        initialDraft = initial
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                PlanAwareErrorSection(message: errorText)
                basicSection
                if draft.isHTTP { httpSection }
                scheduleSection
                regionsSection
                previewSection
            }
            .keyboardDismissible()
            .navigationTitle(check == nil ? LocalizedStringKey("New Health Check") : LocalizedStringKey("Edit Health Check"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { showingDiscardConfirm = true } else { dismiss() }
                    }.disabled(viewModel.isSaving || isPreviewing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(check == nil ? LocalizedStringKey("Create") : LocalizedStringKey("Save")) {
                        if let message = draft.validationError(allRegionsBlocked: allRegionsBlocked) {
                            errorText = message
                        } else if check == nil {
                            Task { await save() }
                        } else {
                            showingSaveConfirm = true
                        }
                    }
                    .disabled(viewModel.isSaving)
                }
            }
            .confirmationDialog("Save Health Check", isPresented: $showingSaveConfirm, titleVisibility: .visible) {
                Button("Save") { Task { await save() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The whole health check configuration will be replaced with these values.")
            }
            .interactiveDismissDisabled(viewModel.isSaving || isPreviewing || hasChanges)
            .savingOverlay(isPresented: viewModel.isSaving)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onChange(of: draft) { _ in
                // A preview result describes the draft it ran with, not later edits.
                if !isPreviewing {
                    previewOutcome = nil
                    previewError = nil
                }
            }
        }
    }

    static func durationLabel(_ seconds: Int) -> String {
        if seconds % 3600 == 0 { return "\(seconds / 3600)h" }
        if seconds % 60 == 0 { return "\(seconds / 60)m" }
        return "\(seconds)s"
    }

    private var basicSection: some View {
        UnifiedCardSection(title: "Origin") {
            UnifiedCardGroup {
                LabeledFormField(
                    title: "Name", icon: AppSymbol.healthCheck, text: $draft.name,
                    prompt: String(localized: "letters, numbers, - and _"), isTechnical: true
                )
                UnifiedCardDivider()
                LabeledFormField(
                    title: "Hostname or IP address", icon: AppSymbol.domain,
                    text: $draft.address, keyboard: .URL, isTechnical: true
                )
                UnifiedCardDivider()
                LabeledFormField(title: "Description", icon: AppSymbol.fileText, text: $draft.description)
                UnifiedCardDivider()
                DropdownMenuRow(
                    title: "Type", icon: AppSymbol.configuration,
                    selection: draft.type,
                    options: HealthCheckDraft.types.map { FeatureOption(value: $0, verbatim: $0) }
                ) { draft.type = $0 }
                    .unifiedCardRow()
                UnifiedCardDivider()
                LabeledFormField(
                    title: "Port", icon: AppSymbol.number, text: $draft.port,
                    prompt: String(localized: "Default"), keyboard: .numberPad, isTechnical: true
                )
                UnifiedCardDivider()
                FeatureToggleRow(
                    title: "Pause", icon: AppSymbol.pause,
                    settingId: nil,
                    isOn: $draft.suspended.wrappedValue
                ) { $draft.suspended.wrappedValue = $0 }
            }
        }
    }

    private var httpSection: some View {
        UnifiedCardSection(title: "HTTP") {
            UnifiedCardGroup {
                DropdownMenuRow(
                    title: "Method", icon: AppSymbol.send,
                    selection: draft.method,
                    options: HealthCheckDraft.methods.map { FeatureOption(value: $0, verbatim: $0) }
                ) { draft.method = $0 }
                    .unifiedCardRow()
                UnifiedCardDivider()
                LabeledFormField(title: "Path", icon: AppSymbol.link, text: $draft.path, isTechnical: true)
                UnifiedCardDivider()
                LabeledFormField(
                    title: "Expected Codes", icon: AppSymbol.number, text: $draft.expectedCodes,
                    prompt: String(localized: "e.g. 200, 2xx"), isTechnical: true
                )
                UnifiedCardDivider()
                LabeledFormField(
                    title: "Expected Response Body", icon: AppSymbol.fileText,
                    text: $draft.expectedBody, autocapitalization: .never
                )
                .autocorrectionDisabled()
                UnifiedCardDivider()
                FeatureToggleRow(
                    title: "Follow Redirects", icon: AppSymbol.redirect,
                    settingId: nil,
                    isOn: $draft.followRedirects.wrappedValue
                ) { $draft.followRedirects.wrappedValue = $0 }
                if draft.type == "HTTPS" {
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Allow Insecure Certificate", icon: AppSymbol.certificateProblem,
                        settingId: nil,
                        isOn: $draft.allowInsecure.wrappedValue
                    ) { $draft.allowInsecure.wrappedValue = $0 }
                }
            }
        }
    }

    private var scheduleSection: some View {
        UnifiedCardSection(title: Text("Schedule"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                HealthCheckStepperRow(
                    title: "Interval", icon: AppSymbol.clock,
                    valueText: Self.durationLabel(draft.interval), value: $draft.interval, range: 5 ... 3600, step: 5
                )
                UnifiedCardDivider()
                HealthCheckStepperRow(
                    title: "Timeout", icon: AppSymbol.timer,
                    valueText: "\(draft.timeout)s", value: $draft.timeout, range: 1 ... 60
                )
                UnifiedCardDivider()
                HealthCheckStepperRow(
                    title: "Retries", icon: AppSymbol.refresh,
                    valueText: "\(draft.retries)", value: $draft.retries, range: 0 ... 5
                )
                UnifiedCardDivider()
                HealthCheckStepperRow(
                    title: "Unhealthy After", icon: AppSymbol.warning,
                    valueText: String(localized: "\(draft.consecutiveFails) failures"),
                    value: $draft.consecutiveFails, range: 1 ... 10
                )
                UnifiedCardDivider()
                HealthCheckStepperRow(
                    title: "Healthy After", icon: AppSymbol.success,
                    valueText: String(localized: "\(draft.consecutiveSuccesses) successes"),
                    value: $draft.consecutiveSuccesses, range: 1 ... 10
                )
            }
        }, footer: {
            FeatureFooter(text: "Shorter intervals notify faster but add load to the origin. Cloudflare rejects intervals below your plan's minimum.")
        })
    }

    private var regionsSection: some View {
        UnifiedCardSection(title: Text("Check Regions"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                ForEach(Array(HealthCheckDraft.regions.enumerated()), id: \.element) { index, region in
                    let blocked = region == HealthCheckDraft.allRegions && allRegionsBlocked
                    if blocked {
                        Button {
                            draft.regions.remove(region)
                        } label: {
                            IconListRow(
                                title: Text(verbatim: region),
                                systemImage: AppSymbol.location,
                                isActive: false
                            ) {
                                PlanBadge(feature: .healthCheckAllRegions, zoneId: zoneId)
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .disabled(!draft.regions.contains(region))
                    } else {
                        SelectionOptionRow(
                            title: Text(verbatim: region),
                            systemImage: AppSymbol.location,
                            isSelected: draft.regions.contains(region)
                        ) {
                            if draft.regions.contains(region) {
                                draft.regions.remove(region)
                            } else {
                                draft.regions.insert(region)
                            }
                        }
                        .unifiedCardRow()
                    }
                    if index < HealthCheckDraft.regions.count - 1 {
                        UnifiedCardDivider()
                    }
                }
            }
        }, footer: {
            FeatureFooter(text: "None selected lets Cloudflare pick a default region.")
        })
    }

    private var previewSection: some View {
        UnifiedCardSection(title: Text("Preview"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                FeatureButtonRow(
                    title: "Test Configuration", icon: AppSymbol.healthCheck,
                    identifier: "healthcheck-preview",
                    trailing: {
                        if isPreviewing { ProgressView() }
                    }
                ) {
                    Task { await runPreview() }
                }
                .disabled(isPreviewing || viewModel.isSaving)

                if let previewOutcome {
                    UnifiedCardDivider()
                    previewResultRow(previewOutcome)
                        .unifiedCardRow()
                }
                if let previewError {
                    UnifiedCardDivider()
                    PlanAwareErrorSection.Row(message: previewError)
                }
            }
        }, footer: {
            FeatureFooter(text: "Runs these settings once without saving. The temporary preview is removed afterwards.")
        })
    }

    @ViewBuilder
    private func previewResultRow(_ outcome: HealthCheckPreviewOutcome) -> some View {
        switch outcome {
        case .healthy:
            IconListRow(title: Text("Healthy"), systemImage: AppSymbol.success, tone: .success)
        case .unhealthy(let reason):
            IconListRow(
                title: Text("Unhealthy"),
                subtitle: reason.map { Text(verbatim: $0) },
                systemImage: AppSymbol.warning,
                tone: .error
            )
        case .pending:
            IconListRow(
                title: Text("No result yet. Try again in a moment."),
                systemImage: AppSymbol.pending,
                isActive: false
            )
        }
    }

    private func runPreview() async {
        if let message = draft.validationError(allRegionsBlocked: allRegionsBlocked) {
            previewError = message
            previewOutcome = nil
            return
        }
        isPreviewing = true
        previewError = nil
        previewOutcome = nil
        switch await viewModel.preview(draft: draft) {
        case .success(let outcome): previewOutcome = outcome
        case .failure(let error): previewError = error.message
        }
        isPreviewing = false
    }

    private func save() async {
        errorText = await viewModel.save(draft: draft, id: check?.id)
        if errorText == nil {
            ToastManager.shared.showSuccess(check == nil ? LocalizedStringKey("Health Check Created") : LocalizedStringKey("Health Check Updated"))
            HapticManager.notification(.success)
            dismiss()
        }
    }
}

/// Schedule stepper in the feature-row shape: icon + name left, theme-colored value and
/// the stepper right, so values line up instead of trailing each label at a different x.
private struct HealthCheckStepperRow: View {
    let title: LocalizedStringKey
    let icon: String
    let valueText: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        LabeledContent {
            HStack(spacing: DesignTokens.Spacing.md) {
                Text(verbatim: valueText)
                    .foregroundStyle(themeAccent)
                    .monospacedDigit()
                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
                    .selectableMenuValue()
                    .accessibilityLabel(Text(title))
                    .accessibilityValue(Text(verbatim: valueText))
            }
        } label: {
            FeatureRowLabel(title: title, icon: icon)
        }
        .unifiedCardRow()
    }
}
