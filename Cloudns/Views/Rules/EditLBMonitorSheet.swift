import SwiftUI

// MARK: Monitor

struct EditLBMonitorSheet: View {
    let monitor: LBMonitor
    @ObservedObject var viewModel: LoadBalancerViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var type: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: type),
            String(describing: description),
            String(describing: method),
            String(describing: path),
            String(describing: port),
            String(describing: expectedCodes),
            String(describing: interval),
            String(describing: timeout),
            String(describing: retries)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var description: String
    @State private var method: String
    @State private var path: String
    @State private var port: String
    @State private var expectedCodes: String
    @State private var interval: Int
    @State private var timeout: Int
    @State private var retries: Int
    @State private var isSaving = false

    static let types = ["http", "https", "tcp", "udp_icmp", "icmp_ping", "smtp"]

    init(monitor: LBMonitor, viewModel: LoadBalancerViewModel) {
        self.monitor = monitor
        self.viewModel = viewModel
        _type = State(initialValue: monitor.type ?? "http")
        _description = State(initialValue: monitor.description ?? "")
        _method = State(initialValue: monitor.method ?? "GET")
        _path = State(initialValue: monitor.path ?? "/")
        _port = State(initialValue: monitor.port.map(String.init) ?? "")
        _expectedCodes = State(initialValue: monitor.expectedCodes ?? "200")
        _interval = State(initialValue: monitor.interval ?? 60)
        _timeout = State(initialValue: monitor.timeout ?? 5)
        _retries = State(initialValue: monitor.retries ?? 2)
    }

    private var isHTTP: Bool { LBEditValidation.isHTTPMonitor(type) }
    private var isValid: Bool {
        if !port.isEmpty {
            guard let portValue = Int(port), (1 ... 65_535).contains(portValue) else { return false }
        } else if LBEditValidation.monitorRequiresPort(type) {
            return false
        }
        if isHTTP && path.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        if isHTTP && HealthCheckDraft.parseCodes(expectedCodes) == nil { return false }
        if timeout >= interval { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Monitor Type") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Type", icon: AppSymbol.healthCheck,
                            selection: type,
                            options: Self.types.map { FeatureOption(value: $0, verbatim: $0.uppercased()) }
                        ) { type = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        LabeledFormField(title: "Description", text: $description)
                    }
                }
                UnifiedCardSection(title: Text("Health Check Request"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        if isHTTP {
                            DropdownMenuRow(
                                title: "Method", icon: AppSymbol.send,
                                selection: method,
                                options: ["GET", "HEAD"].map { FeatureOption(value: $0, verbatim: $0) }
                            ) { method = $0 }
                                .unifiedCardRow()
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Path", text: $path,
                                prompt: String(localized: "e.g. /healthz"), isTechnical: true
                            )
                            UnifiedCardDivider()
                            LabeledFormField(
                                title: "Expected Status Code", text: $expectedCodes,
                                prompt: String(localized: "e.g. 200 or 2xx"), isTechnical: true
                            )
                            UnifiedCardDivider()
                        }
                        LabeledFormField(
                            title: "Port", text: $port,
                            prompt: String(localized: "Default"), keyboard: .numberPad, isTechnical: true
                        )
                    }
                }, footer: {
                    FeatureFooter(
                        text: LBEditValidation.monitorRequiresPort(type)
                            ? LocalizedStringKey("A port is required for TCP, UDP and SMTP checks.")
                            : LocalizedStringKey("Leave the port empty to use the protocol default.")
                    )
                })
                UnifiedCardSection(title: "Check Timing") {
                    UnifiedCardGroup {
                        LBStepperRow(
                            title: "Interval", icon: AppSymbol.clock,
                            valueText: "\(interval)s", value: $interval, range: 10 ... 3600, step: 10
                        )
                        UnifiedCardDivider()
                        LBStepperRow(
                            title: "Timeout", icon: AppSymbol.timer,
                            valueText: "\(timeout)s", value: $timeout, range: 1 ... 30
                        )
                        UnifiedCardDivider()
                        LBStepperRow(
                            title: "Retries", icon: AppSymbol.refresh,
                            valueText: "\(retries)", value: $retries, range: 0 ... 5
                        )
                    }
                }
                if let error = viewModel.errorMessage, !error.isEmpty {
                    PlanAwareErrorSection(message: error)
                }
            }
            .keyboardDismissible()
            .navigationTitle("Edit Health Monitor")
            .onAppear { viewModel.errorMessage = nil }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                saveToolbar(disabled: !isValid || isSaving, saving: isSaving,
                            cancel: { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } },
                            action: save)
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

    private func save() {
        isSaving = true
        let payload = LBMonitorUpdate(
            type: type,
            description: description,
            method: isHTTP ? method : (type == "tcp" ? "connection_established" : nil),
            path: isHTTP ? path : nil,
            port: Int(port),
            retries: retries,
            timeout: timeout,
            interval: interval,
            expectedCodes: isHTTP ? expectedCodes : nil
        )
        Task {
            let ok = await viewModel.updateMonitor(monitorId: monitor.id, payload: payload)
            isSaving = false
            finish(ok, toast: "Health Monitor Updated", dismiss: dismiss)
        }
    }
}

/// Timing stepper in the feature-row shape: icon + name left, theme-colored value and
/// the stepper right, so values line up instead of trailing each label at a different x.
