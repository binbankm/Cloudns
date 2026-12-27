import SwiftUI

// MARK: - AddLBMonitorSheetView (Inlined & Cohesive)

struct AddLBMonitorSheetView: View {
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var monitorType = "http"

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: monitorType),
            String(describing: path),
            String(describing: expectedCodes),
            String(describing: interval),
            String(describing: timeout),
            String(describing: retries)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var path = "/healthz"
    @State private var expectedCodes = "200"
    @State private var interval = 60
    @State private var timeout = 5
    @State private var retries = 2
    @State private var isSaving = false
    @State private var submitError: String?

    let monitorTypes = ["http", "https", "tcp", "udp_icmp", "icmp_ping"]

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if let errorMessage = submitError, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
                UnifiedCardSection(title: "Monitor Type") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Type", icon: AppSymbol.healthCheck,
                            selection: monitorType,
                            options: monitorTypes.map { FeatureOption(value: $0, verbatim: $0.uppercased()) }
                        ) { monitorType = $0 }
                            .unifiedCardRow()
                    }
                }

                // Path / expected codes only exist for HTTP(S); showing them
                // for TCP/ICMP sent meaningless values.
                if monitorType == "http" || monitorType == "https" {
                    UnifiedCardSection(title: "Health Check Request") {
                        UnifiedCardGroup {
                            LabeledFormField(
                                title: "Path", text: $path,
                                prompt: String(localized: "e.g. /healthz"), keyboard: .URL, isTechnical: true
                            )
                            .submitLabel(.next)
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Expected Status Code", text: $expectedCodes,
                                prompt: String(localized: "e.g. 200 or 2xx"),
                                keyboard: .asciiCapable, isTechnical: true
                            )
                            .submitLabel(.done)
                        }
                    }
                }

                UnifiedCardSection(title: "Check Timing") {
                    UnifiedCardGroup {
                        LBStepperRow(
                            title: "Interval", icon: AppSymbol.clock,
                            valueText: "\(interval)s", value: $interval, range: 10 ... 300, step: 10
                        )
                        UnifiedCardDivider()
                        LBStepperRow(
                            title: "Timeout", icon: AppSymbol.timer,
                            valueText: "\(timeout)s", value: $timeout, range: 1 ... 30
                        )
                        UnifiedCardDivider()
                        LBStepperRow(
                            title: "Retries", icon: AppSymbol.refresh,
                            valueText: "\(retries)", value: $retries, range: 1 ... 5
                        )
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("New Health Monitor")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let isHTTP = monitorType == "http" || monitorType == "https"
                            let cleanPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
                            let update = LBMonitorUpdate(
                                type: monitorType,
                                description: isHTTP ? "\(monitorType.uppercased()) on \(cleanPath)" : monitorType.uppercased(),
                                method: isHTTP ? "GET" : nil,
                                path: isHTTP ? cleanPath : nil,
                                port: nil,
                                retries: retries,
                                timeout: timeout,
                                interval: interval,
                                expectedCodes: isHTTP ? expectedCodes.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                            )
                            let success = await viewModel.createMonitor(payload: update)
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Health Monitor Created")
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                                submitError = viewModel.errorMessage
                            }
                            isSaving = false
                        }
                    }
                    .disabled(((monitorType == "http" || monitorType == "https")
                            && (path.trimmingCharacters(in: .whitespaces).isEmpty
                                || HealthCheckDraft.parseCodes(expectedCodes) == nil))
                        || timeout >= interval || isSaving)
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
