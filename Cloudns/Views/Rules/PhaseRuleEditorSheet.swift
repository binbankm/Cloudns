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
    @ObservedObject private var planStore = ZonePlanStore.shared

    @State private var ruleName: String
    @State private var expression: String
    @State private var origin: OriginRuleDraft
    @State private var config: ConfigRuleDraft
    @State private var compression: CompressionRuleDraft
    @State private var customError: CustomErrorRuleDraft
    @State private var isSubmitting = false

    init(zoneId: String, kind: PhaseRuleKind, viewModel: RulesetPhaseViewModel, editing rule: WAFRule?) {
        self.zoneId = zoneId
        self.kind = kind
        self.viewModel = viewModel
        self.editingRule = rule
        let parameters = PhaseRulePayload.parameters(of: rule)
        _ruleName = State(initialValue: rule?.description ?? "")
        _expression = State(initialValue: rule?.expression ?? kind.defaultExpression)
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
            Form {
                Section(header: Text("Rule Details")) {
                    LabeledFormField(title: "Rule Name", text: $ruleName)
                        .autocorrectionDisabled()
                }

                Section(header: Text("When incoming requests match…"), footer: FeatureFooter(text: "Rules language expression.")) {
                    TextEditor(text: $expression)
                        .frame(minHeight: 70)
                        .font(.footnote.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    RegexPlanNotice(expression: expression, zoneId: zoneId)
                }

                switch kind {
                case .origin: originSections
                case .configuration: configSections
                case .compression: compressionSections
                case .customErrors: customErrorSections
                }

                if let validationError {
                    Section {
                        IconListRow(
                            title: Text(verbatim: validationError),
                            systemImage: AppSymbol.warning,
                            tone: .warning
                        )
                    }
                }

                PlanAwareErrorSection(message: viewModel.errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle(editingRule == nil ? kind.newTitle : kind.editTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task { await submit() }
                    }
                    .fontWeight(.semibold)
                    .disabled(validationError != nil || isSubmitting)
                }
            }
            .interactiveDismissDisabled(isSubmitting)
            .savingOverlay(isPresented: isSubmitting)
        }
    }

    // MARK: Origin

    private var hostOverrideBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.originRulesHostOverride, tier: tier)
    }

    @ViewBuilder
    private var originSections: some View {
        Section(footer: FeatureFooter(text: "Available on all plans. Leave empty to keep the original port.")) {
            LabeledFormField(
                title: "Destination Port", text: $origin.originPort,
                prompt: String(localized: "e.g. 8080"), keyboard: .numberPad, isTechnical: true
            )
        }
        Section {
            LabeledFormField(title: "Host Header", text: $origin.hostHeader, isTechnical: true)
            LabeledFormField(
                title: "DNS Record (Resolved Hostname)", text: $origin.originHost, isTechnical: true
            )
            LabeledFormField(title: "SNI", text: $origin.sniValue, isTechnical: true)
        } header: {
            HStack {
                Text("Host, DNS and SNI Overrides")
                Spacer()
                PlanBadge(feature: .originRulesHostOverride, zoneId: zoneId)
            }
        } footer: {
            FeatureFooter(
                text: """
                Cloudflare lists Host header, SNI and DNS record overrides as Enterprise only. A Host \
                header override also changes SNI unless SNI is set.
                """
            )
        }
        .disabled(hostOverrideBlocked && !origin.usesEnterpriseOverride)
    }

    // MARK: Configuration

    @ViewBuilder
    private var configSections: some View {
        Section(header: Text("Settings"),
                footer: FeatureFooter(text: "Only the settings you choose are changed for matching requests; others follow the zone settings.")) {
            ForEach(ConfigRuleDraft.boolKeys, id: \.self) { key in
                FeaturePickerRow(
                    title: Self.configLabel(key), icon: AppSymbol.configuration,
                    settingId: nil,
                    selection: toggleBinding(key).wrappedValue,
                    options: [
                        FeatureOption(value: ConfigRuleDraft.Toggle.unset, title: "Not Set"),
                        FeatureOption(value: ConfigRuleDraft.Toggle.on, title: "On"),
                        FeatureOption(value: ConfigRuleDraft.Toggle.off, title: "Off")
                    ]
                ) { toggleBinding(key).wrappedValue = $0 }
            }
        }
        Section(header: Text("Turn Off for Matching Requests")) {
            ForEach(ConfigRuleDraft.disableKeys, id: \.self) { key in
                FeatureToggleRow(
                    title: Self.configLabel(key), icon: AppSymbol.configuration,
                    settingId: nil,
                    isOn: disableBinding(key).wrappedValue
                ) { disableBinding(key).wrappedValue = $0 }
            }
        }
        Section(header: Text("Options")) {
            ForEach(ConfigRuleDraft.stringOptions, id: \.key) { option in
                Picker(selection: stringBinding(option.key)) {
                    Text("Not Set").tag("")
                    ForEach(option.values, id: \.self) { value in
                        Text(Self.optionLabel(value)).tag(value)
                    }
                } label: {
                    FeatureRowLabel(
                        title: Self.configLabel(option.key),
                        icon: AppSymbol.configuration,
                        badge: option.key == "polish" ? PlanBadge(feature: .polish, zoneId: zoneId) : nil
                    )
                }
                .selectableMenuValue()
                .disabled(option.key == "polish" && CloudflareFeatureCatalog.isBlocked(.polish, tier: tier) && !config.usesPolish)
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
        Section(header: Text("Response")) {
            Picker("Response Type", selection: $customError.source) {
                Text("Inline Content").tag(CustomErrorRuleDraft.Source.inline)
                Text("Custom Error Asset").tag(CustomErrorRuleDraft.Source.asset)
            }
            .selectableMenuValue()
            Picker("Content Type", selection: $customError.contentType) {
                ForEach(CustomErrorRuleDraft.contentTypes, id: \.self) { type in
                    Text(verbatim: type).tag(type)
                }
            }
            .selectableMenuValue()
            LabeledFormField(
                title: "Status Code (Optional)", text: $customError.statusCode,
                prompt: "400–999", keyboard: .numberPad, isTechnical: true
            )
        }
        if customError.source == .asset {
            Section(footer: FeatureFooter(text: "Name of a custom error asset stored in this zone.")) {
                LabeledFormField(
                    title: "Asset Name", text: $customError.assetName,
                    prompt: String(localized: "e.g. maintenance"), isTechnical: true
                )
            }
        } else {
            Section(header: Text("Content"), footer: FeatureFooter(text: "Up to 10 KB. Error tokens such as ::CLIENT_IP:: are replaced by Cloudflare.")) {
                TextEditor(text: $customError.content)
                    .frame(minHeight: 140)
                    .font(.footnote.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text(verbatim: "\(customError.content.utf8.count) / \(CustomErrorRuleDraft.maxContentBytes) B")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(customError.content.utf8.count > CustomErrorRuleDraft.maxContentBytes ? StatusTone.warning.textColor : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    // MARK: Submit

    private var parameters: [String: Any] {
        switch kind {
        case .origin: return origin.parameters()
        case .configuration: return config.parameters()
        case .compression: return compression.parameters()
        case .customErrors: return customError.parameters()
        }
    }

    private func submit() async {
        guard validationError == nil else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        let succeeded: Bool
        do {
            if let rule = editingRule {
                let body = try PhaseRulePayload.editedRule(original: rule, kind: kind, expression: trimmedExpression,
                                                           description: ruleName, parameters: parameters)
                succeeded = await viewModel.saveRuleBody(zoneId: zoneId, ruleId: rule.id,
                                                         body: try JSONSerialization.data(withJSONObject: body))
            } else {
                let body = PhaseRulePayload.newRule(kind: kind, expression: trimmedExpression, description: ruleName,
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
        Section(header: Text("Compression")) {
            Picker("Mode", selection: $compression.mode) {
                Text("Default").tag(CompressionRuleDraft.Mode.defaultBehavior)
                Text("Disable Compression").tag(CompressionRuleDraft.Mode.disable)
                Text("Custom Order").tag(CompressionRuleDraft.Mode.custom)
            }
            .selectableMenuValue()
        }
        if compression.mode == .custom {
            Section(
                header: Text("Algorithm Order"),
                footer: FeatureFooter(
                    text: """
                    Cloudflare uses the first algorithm the visitor supports. Without the Auto fallback, \
                    responses are not compressed when none match.
                    """
                )
            ) {
                ForEach(Array(compression.order.enumerated()), id: \.element) { index, name in
                    HStack(spacing: LayoutSpacing.iconText) {
                        ListRowIcon(icon: AppSymbol.compression)
                        Text(verbatim: "\(index + 1). \(Self.algorithmName(name))")
                        Spacer(minLength: 8)
                        Button {
                            moveAlgorithm(at: index, by: -1)
                        } label: {
                            Image(systemName: AppSymbol.moveUp)
                                .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)
                        .accessibilityLabel("Move Up")
                        Button(role: .destructive) {
                            compression.order.remove(at: index)
                        } label: {
                            Image(systemName: AppSymbol.remove)
                                .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove")
                    }
                }
                ForEach(CompressionRuleDraft.preferenceAlgorithms.filter { !compression.order.contains($0) }, id: \.self) { name in
                    FeatureButtonRow(
                        title: LocalizedStringKey(Self.algorithmName(name)), icon: AppSymbol.add,
                        trailing: { EmptyView() }
                    ) {
                        compression.order.append(name)
                    }
                }
                FeatureToggleRow(
                    title: "Fall Back to Auto", icon: AppSymbol.compression,
                    settingId: nil,
                    isOn: $compression.fallbackAuto.wrappedValue
                ) { $compression.fallbackAuto.wrappedValue = $0 }
            }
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
