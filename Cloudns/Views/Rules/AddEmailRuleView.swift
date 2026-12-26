import SwiftUI

// MARK: - AddEmailRuleView

// Apple HIG Compliant Cloudflare Email Routing Rule Creator

struct AddEmailRuleView: View {
    @ObservedObject var viewModel: EmailRoutingViewModel
    let zoneName: String
    /// When set, the sheet edits this rule (address, status and, for forward rules, the destination).
    let editingRule: EmailRoutingRule?
    @Environment(\.dismiss) private var dismiss

    @State private var customAddress: String
    @State private var destinationAddress: String
    @State private var isEnabled: Bool
    @State private var isSubmitting = false
    @State private var submitError: String?
    @FocusState private var isCustomAddressFocused: Bool

    init(viewModel: EmailRoutingViewModel, zoneName: String = "", editingRule: EmailRoutingRule? = nil) {
        self.viewModel = viewModel
        self.zoneName = zoneName
        self.editingRule = editingRule
        _customAddress = State(initialValue: editingRule?.matchAddress ?? "")
        _destinationAddress = State(initialValue: editingRule?.forwardTo ?? "")
        _isEnabled = State(initialValue: editingRule?.isEnabled ?? true)
    }

    /// Forward destination is edited for new rules and existing forward rules; Worker / Drop actions are kept as they are.
    private var editsDestination: Bool {
        guard let editingRule else { return true }
        return editingRule.actions.isEmpty || editingRule.actions.first?.type == "forward"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: FeatureFooter(text: "The email address on your domain that will receive messages.")) {
                    HStack {
                        LabeledFormField(
                            title: "Custom Address", text: $customAddress,
                            prompt: String(localized: "e.g. info"), keyboard: .emailAddress, autocapitalization: .never
                        )
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($isCustomAddressFocused)
                        Text(verbatim: zoneName.isEmpty ? "@yourdomain.com" : "@\(zoneName)")
                            .foregroundStyle(.secondary)
                    }
                }

                if editingRule != nil {
                    Section {
                        FeatureToggleRow(
                            title: "Enable", icon: AppSymbol.email,
                            settingId: nil,
                            isOn: $isEnabled.wrappedValue
                        ) { $isEnabled.wrappedValue = $0 }
                    }
                }

                if editsDestination {
                    Section(header: Text("Destination"), footer: FeatureFooter(text: "The verified destination address where messages will be forwarded.")) {
                        if viewModel.verifiedDestinations.isEmpty {
                            IconListRow(
                                title: Text("No verified destinations available."),
                                systemImage: AppSymbol.warning,
                                tone: .warning
                            )
                        } else {
                            Picker("Forward to", selection: $destinationAddress) {
                                ForEach(viewModel.destinations.filter { $0.isVerified }) { dest in
                                    Text(verbatim: dest.email).tag(dest.email)
                                }
                            }
                            .selectableMenuValue()
                        }
                    }
                } else if let editingRule {
                    Section {
                        LabeledValueRow(title: "Action", value: editingRule.actionSummary)
                    }
                }

                PlanAwareErrorSection(message: submitError)
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? Text("New Routing Rule") : Text("Edit Routing Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await submitRule()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(customAddress.trimmingCharacters(in: .whitespaces).isEmpty || (editsDestination && destinationAddress.isEmpty) || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .onAppear {
                guard editingRule == nil else { return }
                if let firstVerified = viewModel.destinations.first(where: { $0.isVerified }) {
                    destinationAddress = firstVerified.email
                }
            }
            .savingOverlay(isPresented: isSubmitting)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submitRule() async {
        isSubmitting = true
        submitError = nil

        if let editingRule {
            let saved = await viewModel.updateRule(
                editingRule,
                matchAddress: EmailRoutingRuleEdit.fullAddress(customAddress, zoneName: zoneName),
                destination: editsDestination ? destinationAddress : nil,
                enabled: isEnabled
            )
            isSubmitting = false
            if saved {
                ToastManager.shared.showSuccess("Email Rule Updated")
                dismiss()
            } else {
                submitError = viewModel.errorMessage
            }
            return
        }

        let trimmedCustom = customAddress.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let fullCustomAddress: String
        if trimmedCustom.contains("@") {
            fullCustomAddress = trimmedCustom
        } else if !zoneName.isEmpty {
            fullCustomAddress = "\(trimmedCustom)@\(zoneName)"
        } else {
            fullCustomAddress = trimmedCustom
        }

        let created = await viewModel.createForwardRule(
            name: "Forward \(trimmedCustom)",
            customAddress: fullCustomAddress,
            destinationAddress: destinationAddress
        )

        isSubmitting = false
        if created {
            HapticManager.notification(.success)
            ToastManager.shared.showSuccess("Email Rule Created")
            dismiss()
        } else {
            submitError = viewModel.errorMessage
            HapticManager.notification(.error)
        }
    }
}
