import SwiftUI

// MARK: - PhaseRuleEditorSheet

/// Create / edit form for Origin, Configuration, Compression and Custom Error rules.
/// Edits PATCH the full rule; `action_parameters` keys the form does not show are preserved.
struct PhaseRuleEditorSheet: View {
    let zoneId: String
    let kind: PhaseRuleKind
    @ObservedObject var viewModel: RulesetPhaseViewModel
    let editingRule: WAFRule?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var themeAccent
    @ObservedObject private var planStore = ZonePlanStore.shared

    @State private var ruleName: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: ruleName),
            String(describing: expression),
            String(describing: origin),
            String(describing: config),
            String(describing: compression),
            String(describing: customError)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var expression: String
    @State private var origin: OriginRuleDraft
    @State private var config: ConfigRuleDraft
    @State private var compression: CompressionRuleDraft
    @State private var customError: CustomErrorRuleDraft
    @State private var isSubmitting = false
    @State private var hasAttemptedSave = false

    init(zoneId: String, kind: PhaseRuleKind, viewModel: RulesetPhaseViewModel, editing rule: WAFRule?) {
        self.zoneId = zoneId
        self.kind = kind
        self.viewModel = viewModel
        self.editingRule = rule
        let parameters = PhaseRulePayload.parameters(of: rule)
        _ruleName = State(initialValue: rule?.description ?? "")
        _expression = State(initialValue: rule?.expression ?? "")
        _origin = State(initialValue: rule == nil ? OriginRuleDraft() : OriginRuleDraft(parameters: parameters))
        _config = State(initialValue: rule == nil ? ConfigRuleDraft() : ConfigRuleDraft(parameters: parameters))
        _compression = State(initialValue: rule == nil ? CompressionRuleDraft() : CompressionRuleDraft(parameters: parameters))
        _customError = State(initialValue: rule == nil ? CustomErrorRuleDraft() : CustomErrorRuleDraft(parameters: parameters))
    }

    private var tier: PlanTier { planStore.tier(for: zoneId) }

    private var trimmedExpression: String { expression.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var validationError: String? {
        if trimmedExpression.isEmpty { return String(localized: "Enter an expression.") }
        switch kind {
        case .origin: return origin.validationError
        case .configuration: return config.validationError
        case .compression: return compression.validationError
        case .customErrors: return customError.validationError
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: "Rule Details") {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Rule Name", text: $ruleName)
                            .autocorrectionDisabled()
                    }
                }

                UnifiedCardSection(title: Text("When incoming requests match…"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                            RuleExpressionField(expression: $expression, example: kind.exampleExpression)
                            RegexPlanNotice(expression: expression, zoneId: zoneId)
                        }
                        .unifiedCardRow()
                    }
                }, footer: {
                    FeatureFooter(text: "Rules language expression.")
                })

                switch kind {
                case .origin: originSections
                case .configuration: configSections
                case .compression: compressionSections
                case .customErrors: customErrorSections
                }

                if hasAttemptedSave, let validationError {
                    UnifiedCardGroup {
                        IconListRow(
                            title: Text(verbatim: validationError),
                            systemImage: AppSymbol.warning,
                            tone: .warning
                        )
                        .unifiedCardRow()
                    }
                }

                if let errorMessage = viewModel.errorMessage, !errorMessage.isEmpty {
                    PlanAwareErrorSection(message: errorMessage)
                }
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? kind.newTitle : kind.editTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task { await submit() }
                    }
                    .fontWeight(DesignTokens.Weight.semibold)
                    .disabled(isSubmitting)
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
            .savingOverlay(isPresented: isSubmitting)
            .onAppear { viewModel.errorMessage = nil }
        }
    }

    // MARK: Origin

    private var hostOverrideBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.originRulesHostOverride, tier: tier)
    }

    private var parameters: [String: Any] {
        switch kind {
        case .origin: return origin.parameters()
        case .configuration: return config.parameters()
        case .compression: return compression.parameters()
        case .customErrors: return customError.parameters()
        }
    }

    private func submit() async {
        hasAttemptedSave = true
        guard validationError == nil else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        let succeeded: Bool
        do {
            if let rule = editingRule {
                let body = try PhaseRulePayload.editedRule(original: rule, kind: kind, expression: trimmedExpression,
                                                           description: ruleName.trimmingCharacters(in: .whitespacesAndNewlines), parameters: parameters)
                succeeded = await viewModel.saveRuleBody(zoneId: zoneId, ruleId: rule.id,
                                                         body: try JSONSerialization.data(withJSONObject: body))
            } else {
                let body = PhaseRulePayload.newRule(
                    kind: kind, expression: trimmedExpression,
                    description: ruleName.trimmingCharacters(in: .whitespacesAndNewlines),
                    enabled: true, parameters: parameters)
                succeeded = await viewModel.saveNewRawRule(zoneId: zoneId, phase: kind.phase,
                                                           rule: try JSONSerialization.data(withJSONObject: body))
            }
        } catch {
            viewModel.errorMessage = error.localizedDescription
            return
        }
        if succeeded {
            ToastManager.shared.showSuccess(editingRule == nil ? LocalizedStringKey("Rule Created") : LocalizedStringKey("Rule Updated"))
            dismiss()
        }
    }
}

// MARK: - Compression

extension PhaseRuleEditorSheet {
    // MARK: Compression

    @ViewBuilder
    private var compressionSections: some View {
        UnifiedCardSection(title: "Compression") {
            UnifiedCardGroup {
                DropdownMenuRow(
                    title: "Mode", icon: AppSymbol.compression,
                    selection: compression.mode,
                    options: [
                        FeatureOption(value: CompressionRuleDraft.Mode.defaultBehavior, title: "Default"),
                        FeatureOption(value: CompressionRuleDraft.Mode.disable, title: "Disable Compression"),
                        FeatureOption(value: CompressionRuleDraft.Mode.custom, title: "Custom Order")
                    ]
                ) { compression.mode = $0 }
                    .unifiedCardRow()
            }
        }
        if compression.mode == .custom {
            UnifiedCardSection(title: Text("Algorithm Order"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    ForEach(Array(compression.order.enumerated()), id: \.element) { index, name in
                        if index > 0 {
                            UnifiedCardDivider()
                        }
                        HStack(spacing: DesignTokens.Spacing.md) {
                            // No icon: the same glyph on every row was noise
                            // and squeezed the name into a wrap.
                            Text(verbatim: "\(index + 1). \(Self.algorithmName(name))")
                                .lineLimit(1)
                                .layoutPriority(1)
                            Spacer(minLength: DesignTokens.Spacing.md)
                            Button {
                                moveAlgorithm(at: index, by: -1)
                            } label: {
                                Image(systemName: AppSymbol.moveUp)
                                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel("Move Up")
                            Button {
                                moveAlgorithm(at: index, by: 1)
                            } label: {
                                Image(systemName: AppSymbol.moveDown)
                                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .disabled(index == compression.order.count - 1)
                            .accessibilityLabel("Move Down")
                            Button(role: .destructive) {
                                compression.order.remove(at: index)
                            } label: {
                                Image(systemName: AppSymbol.remove)
                                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove")
                        }
                        .unifiedCardRow()
                    }
                    ForEach(
                        Array(CompressionRuleDraft.preferenceAlgorithms.filter { !compression.order.contains($0) }.enumerated()),
                        id: \.element
                    ) { index, name in
                        if !compression.order.isEmpty || index > 0 {
                            UnifiedCardDivider()
                        }
                        Button {
                            HapticManager.selection()
                            compression.order.append(name)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                Text(verbatim: Self.algorithmName(name))
                                    .font(DesignTokens.Typography.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: DesignTokens.Spacing.md)
                                Text("Add")
                                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.medium))
                                    .foregroundStyle(themeAccent)
                            }
                            .frame(minHeight: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Add \(Self.algorithmName(name))"))
                        .unifiedCardRow()
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Fall Back to Auto", icon: AppSymbol.compression,
                        settingId: nil,
                        isOn: $compression.fallbackAuto.wrappedValue
                    ) { $compression.fallbackAuto.wrappedValue = $0 }
                }
            }, footer: {
                FeatureFooter(
                    text: """
                    Cloudflare uses the first algorithm the visitor supports. Without the Auto fallback, \
                    responses are not compressed when none match.
                    """
                )
            })
        }
    }

    private func moveAlgorithm(at index: Int, by offset: Int) {
        let target = index + offset
        guard compression.order.indices.contains(target) else { return }
        compression.order.swapAt(index, target)
    }

    static func algorithmName(_ name: String) -> String {
        switch name {
        case "zstd": return "Zstandard"
        case "brotli": return "Brotli"
        case "gzip": return "Gzip"
        default: return name
        }
    }
}

// MARK: - Sections

extension PhaseRuleEditorSheet {
    @ViewBuilder
    private var originSections: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                LabeledFormField(
                    title: "Destination Port", text: $origin.originPort,
                    prompt: String(localized: "e.g. 8080"), keyboard: .numberPad, isTechnical: true
                )
            }
        } footer: {
            FeatureFooter(text: "Available on all plans. Leave empty to keep the original port.")
        }
        UnifiedCardSection(title: Text("Host, DNS and SNI Overrides"), trailing: {
            PlanBadge(feature: .originRulesHostOverride, zoneId: zoneId)
        }, content: {
            UnifiedCardGroup {
                LabeledFormField(title: "Host Header", text: $origin.hostHeader, isTechnical: true)
                UnifiedCardDivider()
                LabeledFormField(
                    title: "DNS Record (Resolved Hostname)", text: $origin.originHost, isTechnical: true
                )
                UnifiedCardDivider()
                LabeledFormField(title: "SNI", text: $origin.sniValue, isTechnical: true)
            }
        }, footer: {
            FeatureFooter(
                text: """
                Cloudflare lists Host header, SNI and DNS record overrides as Enterprise only. A Host \
                header override also changes SNI unless SNI is set.
                """
            )
        })
        .disabled(hostOverrideBlocked && !origin.usesEnterpriseOverride)
    }

    // MARK: Configuration

    @ViewBuilder
    private var configSections: some View {
        UnifiedCardSection(title: Text("Settings"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                ForEach(Array(ConfigRuleDraft.boolKeys.enumerated()), id: \.element) { index, key in
                    if index > 0 {
                        UnifiedCardDivider()
                    }
                    StackedChoiceRow(
                        title: Self.configLabel(key),
                        selection: toggleBinding(key).wrappedValue,
                        options: [
                            FeatureOption(value: ConfigRuleDraft.Toggle.unset, title: "Not Set"),
                            FeatureOption(value: ConfigRuleDraft.Toggle.on, title: "On"),
                            FeatureOption(value: ConfigRuleDraft.Toggle.off, title: "Off")
                        ]
                    ) { toggleBinding(key).wrappedValue = $0 }
                }
            }
        }, footer: {
            FeatureFooter(text: "Only the settings you choose are changed for matching requests; others follow the zone settings.")
        })
        UnifiedCardSection(title: "Turn Off for Matching Requests") {
            UnifiedCardGroup {
                ForEach(Array(ConfigRuleDraft.disableKeys.enumerated()), id: \.element) { index, key in
                    if index > 0 {
                        UnifiedCardDivider()
                    }
                    FeatureToggleRow(
                        title: Self.configLabel(key), icon: AppSymbol.configuration,
                        settingId: nil,
                        isOn: disableBinding(key).wrappedValue
                    ) { disableBinding(key).wrappedValue = $0 }
                }
            }
        }
        UnifiedCardSection(title: "Options") {
            UnifiedCardGroup {
                ForEach(Array(ConfigRuleDraft.stringOptions.enumerated()), id: \.element.key) { index, option in
                    if index > 0 {
                        UnifiedCardDivider()
                    }
                    StackedMenuRow(
                        title: Self.configLabel(option.key),
                        badge: option.key == "polish" ? PlanBadge(feature: .polish, zoneId: zoneId) : nil,
                        selection: stringBinding(option.key).wrappedValue,
                        options: [FeatureOption(value: "", title: "Not Set")]
                            + option.values.map { FeatureOption(value: $0, title: Self.optionLabel($0)) },
                        isDisabled: option.key == "polish"
                            && CloudflareFeatureCatalog.isBlocked(.polish, tier: tier) && !config.usesPolish
                    ) { stringBinding(option.key).wrappedValue = $0 }
                }
            }
        }
    }

    private func toggleBinding(_ key: String) -> Binding<ConfigRuleDraft.Toggle> {
        Binding(get: { config.toggle(key) }, set: { config.toggles[key] = $0 })
    }

    private func disableBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { config.disabled.contains(key) },
            set: { isOn in
                if isOn { config.disabled.insert(key) } else { config.disabled.remove(key) }
            }
        )
    }

    private func stringBinding(_ key: String) -> Binding<String> {
        Binding(get: { config.strings[key] ?? "" }, set: { config.strings[key] = $0 })
    }

    static func configLabel(_ key: String) -> LocalizedStringKey {
        switch key {
        case "automatic_https_rewrites": return "Automatic HTTPS Rewrites"
        case "bic": return "Browser Integrity Check"
        case "email_obfuscation": return "Email Obfuscation"
        case "fonts": return "Cloudflare Fonts"
        case "hotlink_protection": return "Hotlink Protection"
        case "content_converter": return "Markdown for Agents"
        case "opportunistic_encryption": return "Opportunistic Encryption"
        case "rocket_loader": return "Rocket Loader"
        case "disable_google_tag_gateway": return "Google tag gateway"
        case "disable_rum": return "Web Analytics (RUM)"
        case "disable_zaraz": return "Zaraz"
        case "ssl": return "SSL/TLS Encryption Mode"
        case "security_level": return "Security Level"
        case "polish": return "Polish"
        case "request_body_buffering": return "Request Body Buffering"
        case "response_body_buffering": return "Response Body Buffering"
        default: return LocalizedStringKey(key)
        }
    }

    static func optionLabel(_ value: String) -> LocalizedStringKey {
        switch value {
        case "off": return "Off"
        case "flexible": return "Flexible"
        case "full": return "Full"
        case "strict": return "Full (Strict)"
        case "origin_pull": return "Strict (SSL-Only Origin Pull)"
        case "essentially_off": return "Essentially Off"
        case "under_attack": return "Under Attack Mode"
        case "lossless": return "Lossless"
        case "lossy": return "Lossy"
        case "webp": return "WebP"
        case "standard": return "Standard"
        case "none": return "Off" // "None" is translated as a status ("正常") elsewhere
        default: return LocalizedStringKey(value)
        }
    }

    // MARK: Custom errors

    @ViewBuilder
    private var customErrorSections: some View {
        UnifiedCardSection(title: "Response") {
            UnifiedCardGroup {
                DropdownMenuRow(
                    title: "Response Type", icon: AppSymbol.customErrors,
                    selection: customError.source,
                    options: [
                        FeatureOption(value: CustomErrorRuleDraft.Source.inline, title: "Inline Content"),
                        FeatureOption(value: CustomErrorRuleDraft.Source.asset, title: "Custom Error Asset")
                    ]
                ) { customError.source = $0 }
                    .unifiedCardRow()
                UnifiedCardDivider()
                DropdownMenuRow(
                    title: "Content Type", icon: AppSymbol.fileText,
                    selection: customError.contentType,
                    options: CustomErrorRuleDraft.contentTypes.map {
                        FeatureOption(value: $0, title: LocalizedStringKey($0))
                    }
                ) { customError.contentType = $0 }
                    .unifiedCardRow()
                UnifiedCardDivider()
                LabeledFormField(
                    title: "Status Code (Optional)", text: $customError.statusCode,
                    prompt: "400–999", keyboard: .numberPad, isTechnical: true
                )
            }
        }
        if customError.source == .asset {
            UnifiedCardSection {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Asset Name", text: $customError.assetName,
                        prompt: String(localized: "e.g. maintenance"), isTechnical: true
                    )
                }
            } footer: {
                FeatureFooter(text: "Name of a custom error asset stored in this zone.")
            }
        } else {
            UnifiedCardSection(title: Text("Content"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                        TextEditor(text: $customError.content)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                            .font(DesignTokens.Typography.footnote.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Text(verbatim: "\(customError.content.utf8.count) / \(CustomErrorRuleDraft.maxContentBytes) B")
                            .font(DesignTokens.Typography.caption.monospacedDigit())
                            .foregroundStyle(
                                customError.content.utf8.count > CustomErrorRuleDraft.maxContentBytes
                                    ? StatusTone.warning.textColor : Color.secondary
                            )
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .unifiedCardRow()
                }
            }, footer: {
                FeatureFooter(text: "Up to 10 KB. Error tokens such as ::CLIENT_IP:: are replaced by Cloudflare.")
            })
        }
    }

    // MARK: Submit
}
