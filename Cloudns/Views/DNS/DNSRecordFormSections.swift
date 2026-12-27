import Network
import SwiftUI

extension DNSRecordFormView {
    @ViewBuilder
    var recordSection: some View {
        UnifiedCardSection(title: Text("Record Details"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                if isEditing {
                    // Cloudflare no longer allows changing a record's type through the API.
                    LabeledValueRow(title: "Type", value: type, isTechnical: true)
                } else {
                    DropdownMenuRow(
                        title: "Type", icon: AppSymbol.dnsRecords,
                        selection: type,
                        options: recordTypes.map { FeatureOption(value: $0, verbatim: $0) }
                    ) { type = $0 }
                        .unifiedCardRow()
                        .onChange(of: type) { _ in
                            if !isProxySupported {
                                proxied = false
                            }
                        }
                }

                UnifiedCardDivider()
                LabeledFormField(
                    title: "Name", text: $name,
                    prompt: String(localized: "e.g. @ or www"), keyboard: .URL, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .name)
                .onSubmit {
                    if type == "SRV" {
                        focusedField = .srvService
                    } else if type == "CAA" {
                        focusedField = .caaFlags
                    } else if type == "HTTPS" || type == "SVCB" {
                        focusedField = .priority
                    } else if let first = structuredFields.first {
                        focusedField = .structured(first)
                    } else {
                        focusedField = .content
                    }
                }

                if type == "SRV" {
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Service", text: $srvService,
                        prompt: String(localized: "e.g. _sip"), keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .srvService)
                    .onSubmit { focusedField = .priority }
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Protocol", icon: AppSymbol.network,
                        selection: srvProto,
                        options: ["_tcp", "_udp", "_tls"].map { FeatureOption(value: $0, verbatim: $0) }
                    ) { srvProto = $0 }
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Priority", text: $priority,
                        prompt: String(localized: "e.g. 10"), keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .priority)
                    .onSubmit { focusedField = .srvWeight }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Weight", text: $srvWeight,
                        prompt: String(localized: "e.g. 5"), keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .srvWeight)
                    .onSubmit { focusedField = .srvPort }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Port", text: $srvPort,
                        prompt: String(localized: "e.g. 443"), keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .srvPort)
                    .onSubmit { focusedField = .srvTarget }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Target", text: $srvTarget,
                        prompt: String(localized: "e.g. example.com"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .srvTarget)
                    .onSubmit { focusedField = tagsOrCommentField }
                    UnifiedCardDivider()
                    LabeledValueRow(
                        title: "Record Name",
                        value: SRVRecordName.compose(service: srvService, proto: srvProto, name: name.isEmpty ? "@" : name),
                        isTechnical: true
                    )
                } else if type == "CAA" {
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Flags", text: $caaFlags,
                        prompt: String(localized: "e.g. 0"), keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .caaFlags)
                    UnifiedCardDivider()
                    DropdownMenuRow(
                        title: "Tag", icon: AppSymbol.customHostname,
                        selection: caaTag,
                        options: ["issue", "issuewild", "iodef"].map { FeatureOption(value: $0, verbatim: $0) }
                    ) { caaTag = $0 }
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Value", text: $caaValue,
                        prompt: String(localized: "e.g. letsencrypt.org"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .caaValue)
                    .onSubmit { focusedField = tagsOrCommentField }
                } else if type == "HTTPS" || type == "SVCB" {
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Priority", text: $priority,
                        prompt: String(localized: "e.g. 1"), keyboard: .numberPad, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .priority)
                    .onSubmit { focusedField = .httpsTarget }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Target", text: $httpsTarget,
                        prompt: String(localized: "e.g. . or domain.com"), keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .httpsTarget)
                    .onSubmit { focusedField = .httpsParams }
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Value / Params", text: $httpsParams,
                        prompt: String(localized: "e.g. alpn=\"h3,h2\" port=443"), isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .httpsParams)
                    .onSubmit { focusedField = tagsOrCommentField }
                } else if !structuredFields.isEmpty {
                    ForEach(structuredFields, id: \.self) { field in
                        UnifiedCardDivider()
                        structuredFieldRow(field)
                    }
                } else if type == "TXT" {
                    UnifiedCardDivider()
                    txtContentField
                } else {
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Content", text: $content,
                        prompt: contentPrompt,
                        keyboard: type == "A" || type == "AAAA" ? .numbersAndPunctuation : .URL,
                        isTechnical: true
                    )
                    .submitLabel(.next)
                    .focused($focusedField, equals: .content)
                    .onSubmit {
                        if type == "MX" {
                            focusedField = .priority
                        } else {
                            focusedField = tagsOrCommentField
                        }
                    }
                }
            }
        }, footer: {
            if isEditing {
                FeatureFooter(text: "The record type can't be changed. To use a different type, delete this record and create a new one.")
            }
        })
    }

    /// Stacked multi-line editor for TXT content (SPF/DKIM values run long);
    /// the label stays visible and the whole value can be read while editing.
    private var txtContentField: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Content")
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
            ZStack(alignment: .topLeading) {
                if content.isEmpty {
                    Text(verbatim: contentPrompt)
                        .font(DesignTokens.Typography.body.monospaced())
                        .foregroundStyle(.tertiary)
                        .padding(.top, DesignTokens.Spacing.md)
                        .padding(.leading, DesignTokens.Spacing.xs)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $content)
                    .scrollContentBackground(.hidden)
                    .font(DesignTokens.Typography.body.monospaced())
                    .frame(minHeight: DesignTokens.Layout.editorMinHeightCompact)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .content)
                    .accessibilityLabel(Text("Content"))
            }
        }
        .unifiedCardRow()
    }

    @ViewBuilder
    var configurationSection: some View {
        UnifiedCardSection(title: Text("Configuration"), trailing: { EmptyView() }, content: {
            UnifiedCardGroup {
                if type == "MX" || type == "URI" {
                    LabeledFormField(title: "Priority", text: $priority, keyboard: .numberPad, isTechnical: true)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .priority)
                        .onSubmit { focusedField = tagsOrCommentField }
                }

                if isProxySupported {
                    FeatureToggleRow(
                        title: "Proxy Status", icon: AppSymbol.cloud,
                        settingId: nil,
                        isOn: proxied,
                        subtitle: proxied ? Text("Proxied") : Text("DNS Only")
                    ) { proxied = $0 }
                }

                if type == "MX" || type == "URI" || isProxySupported {
                    UnifiedCardDivider()
                }
                DropdownMenuRow(
                    title: "TTL", icon: AppSymbol.clock,
                    selection: ttl,
                    options: ttlOptions.map { FeatureOption(value: $0.0, title: LocalizedStringKey($0.1)) }
                ) { ttl = $0 }
                    .unifiedCardRow()
                    .disabled(ttlIsAutomatic)
            }
        }, footer: {
            if ttlIsAutomatic {
                FeatureFooter(text: "Cloudflare manages the TTL of proxied records automatically.")
            }
        })
        .onChange(of: proxied) { isProxied in
            if isProxied && isProxySupported { ttl = 1 }
        }
    }

    @ViewBuilder
    var tagsSection: some View {
        UnifiedCardSection(content: {
            UnifiedCardGroup {
                LabeledFormField(
                    title: "Tags", text: $tagsText,
                    prompt: String(localized: "comma separated, e.g. prod, api"), isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .tags)
                .onSubmit { focusedField = .comment }
                .disabled(tagsUnavailable && tagsText.isEmpty)

                UnifiedCardDivider()
                LabeledFormField(
                    title: "Comment", text: $comment,
                    prompt: String(localized: "Add a note about this record"), autocapitalization: .never
                )
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focusedField, equals: .comment)
                .onSubmit {
                    focusedField = nil
                    if canSave {
                        Task { await saveRecord() }
                    }
                }
            }
        }, footer: { tagsFooter })
    }

    @ViewBuilder
    private func structuredFieldRow(_ field: DNSStructuredRecordField) -> some View {
        let fields = structuredFields
        let next = fields.firstIndex(of: field).flatMap { idx in idx + 1 < fields.count ? fields[idx + 1] : nil }
        LabeledFormField(
            title: LocalizedStringKey(field.title), text: structuredBinding(field),
            prompt: field.placeholder,
            keyboard: field.isNumeric ? .numberPad : .asciiCapable, isTechnical: true
        )
        .submitLabel(.next)
        .focused($focusedField, equals: .structured(field))
        .onSubmit {
            if let next {
                focusedField = .structured(next)
            } else {
                focusedField = type == "URI" ? FocusField.priority : tagsOrCommentField
            }
        }
    }

    @ViewBuilder
    private var tagsFooter: some View {
        if tagsUnavailable {
            FeatureFooter(text: "Record tags are not included in the Free plan (quota 0). Comments are available.")
        }
    }

    func saveRecord() async {
        if type == "A" {
            if IPv4Address(content.trimmingCharacters(in: .whitespacesAndNewlines)) == nil {
                errorMessage = String(localized: "Invalid IPv4 address format.")
                ToastManager.shared.showError("Invalid IPv4 address format.")
                return
            }
        } else if type == "AAAA" {
            if IPv6Address(content.trimmingCharacters(in: .whitespacesAndNewlines)) == nil {
                errorMessage = String(localized: "Invalid IPv6 address format.")
                ToastManager.shared.showError("Invalid IPv6 address format.")
                return
            }
        }

        isSaving = true
        errorMessage = nil

        var payloadData: DNSRecordData?
        var finalContent: String? = content
        var finalPriority: Int?

        if type == "SRV" {
            let srvPriority = Int(priority) ?? 10
            // Cloudflare ignores data.service/proto/name; they go into the record name instead.
            payloadData = DNSRecordData(
                priority: srvPriority,
                weight: Int(srvWeight) ?? 1,
                port: Int(srvPort) ?? 443,
                target: srvTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            finalContent = nil
            finalPriority = srvPriority
        } else if type == "CAA" {
            payloadData = DNSRecordData(
                flags: Int(caaFlags) ?? 0,
                tag: caaTag,
                value: caaValue.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            finalContent = nil
        } else if type == "HTTPS" || type == "SVCB" {
            let httpsPriority = Int(priority) ?? 1
            finalPriority = httpsPriority
            let target = httpsTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            let params = httpsParams.trimmingCharacters(in: .whitespacesAndNewlines)
            finalContent = params.isEmpty ? "\(httpsPriority) \(target)" : "\(httpsPriority) \(target) \(params)"
        } else if DNSStructuredRecordField.isStructured(type) {
            do {
                payloadData = try DNSRecordData.structured(type: type, values: structuredValues)
            } catch {
                errorMessage = error.localizedDescription
                HapticManager.notification(.error)
                isSaving = false
                return
            }
            finalContent = nil
            if type == "URI" {
                finalPriority = Int(priority) ?? 10
            }
        } else if type == "MX" {
            finalPriority = Int(priority) ?? 10
        }

        var seenTags = Set<String>()
        let tagsList = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seenTags.insert($0).inserted }
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)

        let payload = DNSRecordPayload(
            type: type,
            name: submittedName.trimmingCharacters(in: .whitespacesAndNewlines),
            content: finalContent?.trimmingCharacters(in: .whitespacesAndNewlines),
            ttl: ttlIsAutomatic ? 1 : ttl,
            proxied: isProxySupported ? proxied : nil,
            priority: finalPriority,
            comment: trimmedComment.isEmpty ? nil : trimmedComment,
            tags: tagsList.isEmpty ? nil : tagsList,
            data: payloadData
        )

        do {
            if let existingRecord = existingRecord {
                try await viewModel.updateRecord(recordId: existingRecord.id, payload: payload)
            } else {
                try await viewModel.addRecord(payload: payload)
            }
            ToastManager.shared.showSuccess("DNS Record Saved")
            dismiss()
        } catch {
            HapticManager.notification(.error)
            errorMessage = APIError.formatCloudflareError(error.localizedDescription)
        }

        isSaving = false
    }
}
