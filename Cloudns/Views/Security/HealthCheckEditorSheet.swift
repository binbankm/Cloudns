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

    init(viewModel: HealthChecksViewModel, check: HealthCheck?, allRegionsBlocked: Bool, zoneId: String) {
        self.viewModel = viewModel
        self.check = check
        self.allRegionsBlocked = allRegionsBlocked
        self.zoneId = zoneId
        _draft = State(initialValue: check.map(HealthCheckDraft.init(check:)) ?? HealthCheckDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                basicSection
                if draft.isHTTP { httpSection }
                scheduleSection
                regionsSection
                previewSection
                PlanAwareErrorSection(message: errorText)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(check == nil ? LocalizedStringKey("New Health Check") : LocalizedStringKey("Edit Health Check"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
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
            .interactiveDismissDisabled(viewModel.isSaving)
            .savingOverlay(isPresented: viewModel.isSaving)
        }
    }

    private var basicSection: some View {
        Section("Origin") {
            LabeledFormField(
                title: "Name", text: $draft.name,
                prompt: String(localized: "letters, numbers, - and _"), isTechnical: true
            )
            LabeledFormField(
                title: "Hostname or IP address", text: $draft.address, keyboard: .URL, isTechnical: true
            )
            LabeledFormField(title: "Description", text: $draft.description)
            Picker("Type", selection: $draft.type) {
                ForEach(HealthCheckDraft.types, id: \.self) { Text(verbatim: $0).tag($0) }
            }
            .selectableMenuValue()
            LabeledFormField(
                title: "Port", text: $draft.port,
                prompt: String(localized: "Default"), keyboard: .numberPad, isTechnical: true
            )
            FeatureToggleRow(
                title: "Paused", icon: AppSymbol.pause,
                settingId: nil,
                isOn: $draft.suspended.wrappedValue
            ) { $draft.suspended.wrappedValue = $0 }
        }
    }

    private var httpSection: some View {
        Section("HTTP") {
            Picker("Method", selection: $draft.method) {
                ForEach(HealthCheckDraft.methods, id: \.self) { Text(verbatim: $0).tag($0) }
            }
            .selectableMenuValue()
            LabeledFormField(title: "Path", text: $draft.path, isTechnical: true)
            LabeledFormField(
                title: "Expected Codes", text: $draft.expectedCodes,
                prompt: String(localized: "e.g. 200, 2xx"), isTechnical: true
            )
            LabeledFormField(
                title: "Expected Response Body", text: $draft.expectedBody, autocapitalization: .never
            )
            .autocorrectionDisabled()
            FeatureToggleRow(
                title: "Follow Redirects", icon: AppSymbol.redirect,
                settingId: nil,
                isOn: $draft.followRedirects.wrappedValue
            ) { $draft.followRedirects.wrappedValue = $0 }
            if draft.type == "HTTPS" {
                FeatureToggleRow(
                    title: "Allow Insecure Certificate", icon: AppSymbol.certificateProblem,
                    settingId: nil,
                    isOn: $draft.allowInsecure.wrappedValue
                ) { $draft.allowInsecure.wrappedValue = $0 }
            }
        }
    }

    private var scheduleSection: some View {
        Section {
            Stepper("Interval: \(draft.interval) s", value: $draft.interval, in: 5 ... 3600, step: 5)
                .selectableMenuValue()
            Stepper("Timeout: \(draft.timeout) s", value: $draft.timeout, in: 1 ... 60)
                .selectableMenuValue()
            Stepper("Retries: \(draft.retries)", value: $draft.retries, in: 0 ... 5)
                .selectableMenuValue()
            Stepper("Unhealthy after \(draft.consecutiveFails) failures", value: $draft.consecutiveFails, in: 1 ... 10)
                .selectableMenuValue()
            Stepper("Healthy after \(draft.consecutiveSuccesses) successes", value: $draft.consecutiveSuccesses, in: 1 ... 10)
                .selectableMenuValue()
        } header: {
            Text("Schedule")
        } footer: {
            FeatureFooter(text: "Shorter intervals notify faster but add load to the origin. Cloudflare rejects intervals below your plan's minimum.")
        }
    }

    private var regionsSection: some View {
        Section {
            ForEach(HealthCheckDraft.regions, id: \.self) { region in
                let blocked = region == HealthCheckDraft.allRegions && allRegionsBlocked
                Button {
                    if draft.regions.contains(region) {
                        draft.regions.remove(region)
                    } else {
                        draft.regions.insert(region)
                    }
                } label: {
                    HStack {
                        Text(verbatim: region).foregroundStyle(blocked ? .secondary : .primary)
                        Spacer()
                        if blocked {
                            PlanBadge(feature: .healthCheckAllRegions, zoneId: zoneId)
                        } else {
                            SelectionCheckmark(isSelected: draft.regions.contains(region))
                        }
                    }
                }
                .disabled(blocked && !draft.regions.contains(region))
            }
        } header: {
            Text("Check Regions")
        } footer: {
            FeatureFooter(text: "None selected lets Cloudflare pick a default region.")
        }
    }

    private var previewSection: some View {
        Section {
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
                previewResultRow(previewOutcome)
            }
            if let previewError {
                PlanAwareErrorSection.Row(message: previewError)
            }
        } header: {
            Text("Preview")
        } footer: {
            FeatureFooter(text: "Runs these settings once without saving. The temporary preview is removed afterwards.")
        }
    }

    @ViewBuilder
    private func previewResultRow(_ outcome: HealthCheckPreviewOutcome) -> some View {
        switch outcome {
        case .healthy:
            Label("Healthy", systemImage: AppSymbol.success)
                .foregroundStyle(StatusTone.success.textColor)
        case .unhealthy(let reason):
            VStack(alignment: .leading, spacing: 4) {
                Label("Unhealthy", systemImage: AppSymbol.warning)
                    .foregroundStyle(StatusTone.error.textColor)
                if let reason {
                    Text(verbatim: reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .pending:
            Label("No result yet. Try again in a moment.", systemImage: AppSymbol.pending)
                .foregroundStyle(.secondary)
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
