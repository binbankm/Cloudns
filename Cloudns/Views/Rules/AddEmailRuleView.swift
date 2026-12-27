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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: customAddress),
            String(describing: destinationAddress),
            String(describing: isEnabled)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var destinationAddress: String
    @State private var isEnabled: Bool
    @State private var isSubmitting = false
    @State private var submitError: String?
    @FocusState private var isCustomAddressFocused: Bool

    init(viewModel: EmailRoutingViewModel, zoneName: String = "", editingRule: EmailRoutingRule? = nil) {
        self.viewModel = viewModel
        self.zoneName = zoneName
        self.editingRule = editingRule
        // The field is the local part; the zone suffix is drawn beside it.
        // Seeding the full address showed "info@example.com @example.com".
        let match = editingRule?.matchAddress ?? ""
        let suffix = zoneName.isEmpty ? "" : "@\(zoneName)"
        _customAddress = State(initialValue: !suffix.isEmpty && match.lowercased().hasSuffix(suffix.lowercased())
            ? String(match.dropLast(suffix.count)) : match)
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
            UnifiedCardPage {
                if let errorMessage = submitError, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
                UnifiedCardSection {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            Text("Custom Address")
                                .font(DesignTokens.Typography.subheadline)
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.xs) {
                                TextField(
                                    "Custom Address", text: $customAddress,
                                    prompt: Text(String(localized: "e.g. info"))
                                )
                                .font(DesignTokens.Typography.body.monospaced())
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .focused($isCustomAddressFocused)
                                .frame(minHeight: DesignTokens.Touch.minimum)
                                Text(verbatim: zoneName.isEmpty ? "@yourdomain.com" : "@\(zoneName)")
                                    .font(DesignTokens.Typography.body.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .layoutPriority(-1)
                            }
                        }
                        .unifiedCardRow()
                    }
                } footer: {
                    FeatureFooter(text: "The email address on your domain that will receive messages.")
                }

                if editingRule != nil {
                    UnifiedCardGroup {
                        FeatureToggleRow(
                            title: "Enable", icon: AppSymbol.email,
                            settingId: nil,
                            isOn: $isEnabled.wrappedValue
                        ) { $isEnabled.wrappedValue = $0 }
                    }
                }

                if editsDestination {
                    UnifiedCardSection(title: Text("Destination"), trailing: { EmptyView() }, content: {
                        UnifiedCardGroup {
                            if viewModel.verifiedDestinations.isEmpty {
                                IconListRow(
                                    title: Text("No verified destinations available."),
                                    systemImage: AppSymbol.warning,
                                    tone: .warning
                                )
                                .unifiedCardRow()
                            } else {
                                DropdownMenuRow(
                                    title: "Forward to", icon: AppSymbol.send,
                                    selection: destinationAddress,
                                    // Keep a since-unverified current destination selectable.
                                    options: viewModel.destinations.filter(\.isVerified).map {
                                        FeatureOption(value: $0.email, verbatim: $0.email)
                                    } + (!destinationAddress.isEmpty
                                        && !viewModel.destinations.contains(where: { $0.isVerified && $0.email == destinationAddress })
                                        ? [FeatureOption(value: destinationAddress, verbatim: destinationAddress)] : [])
                                ) { destinationAddress = $0 }
                                    .unifiedCardRow()
                            }
                        }
                    }, footer: {
                        FeatureFooter(text: "The verified destination address where messages will be forwarded.")
                    })
                } else if let editingRule {
                    UnifiedCardGroup {
                        LabeledValueRow(title: "Action", value: editingRule.actionSummary)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? Text("New Routing Rule") : Text("Edit Routing Rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await submitRule()
                        }
                    }
                    .fontWeight(DesignTokens.Weight.semibold)
                    .disabled(!isValidAddress || (editsDestination && destinationAddress.isEmpty) || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .onAppear {
                guard editingRule == nil else { return }
                if let firstVerified = viewModel.destinations.first(where: { $0.isVerified }) {
                    destinationAddress = firstVerified.email
                }
            }
            .savingOverlay(isPresented: isSubmitting)
        }
        .presentationDetents([.medium, .large])
        .sheetPageBackground()
        .presentationDragIndicator(.visible)
    }

    private var isValidAddress: Bool {
        let local = customAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        return !local.isEmpty && !local.contains(" ") && !local.contains("@")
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
