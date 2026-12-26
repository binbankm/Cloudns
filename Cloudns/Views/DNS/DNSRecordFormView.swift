import Network
import SwiftUI

// MARK: - DNSRecordFormView

// Apple HIG Compliant DNS Record Creation and Editing Form

struct DNSRecordFormView: View {
    @Environment(\.dismiss) var dismiss

    let viewModel: DNSRecordsViewModel
    let existingRecord: DNSRecord? // If nil, we are creating a new record

    @State private var type: String = "A"
    @State private var name: String = ""
    @State private var content: String = ""
    @State private var proxied: Bool = false
    @State private var ttl: Int = 1 // 1 means Auto in Cloudflare
    @State private var priority: String = "10" // Used for MX, SRV, URI, HTTPS
    @State private var comment: String = ""
    @State private var tagsText: String = ""

    // SRV specific
    @State private var srvService: String = "_sip"
    @State private var srvProto: String = "_tcp"
    @State private var srvWeight: String = "1"
    @State private var srvPort: String = "443"
    @State private var srvTarget: String = ""

    // CAA specific
    @State private var caaFlags: String = "0"
    @State private var caaTag: String = "issue"
    @State private var caaValue: String = ""

    // HTTPS / SVCB specific
    @State private var httpsTarget: String = "."
    @State private var httpsParams: String = "alpn=\"h3,h2\" port=443"

    // TLSA / SMIMEA / SSHFP / DS / CERT / DNSKEY / NAPTR / URI (submitted as `data`)
    @State private var structuredValues: [DNSStructuredRecordField: String] = [:]
    private let initialStructuredValues: [DNSStructuredRecordField: String]

    @State private var isSaving = false
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State private var errorMessage: String?
    @State private var showingDiscardConfirmation = false

    enum FocusField: Hashable {
        case name, content, comment, tags, priority, srvService, srvPort, srvWeight, srvTarget, caaFlags, caaValue, httpsTarget, httpsParams
        case structured(DNSStructuredRecordField)
    }

    @FocusState private var focusedField: FocusField?

    let recordTypes = [
        "A", "AAAA", "CNAME", "HTTPS", "SVCB", "TXT", "MX", "NS", "SRV", "CAA",
        "PTR", "CERT", "DNSKEY", "DS", "NAPTR", "SMIMEA", "SSHFP", "TLSA", "URI"
    ]
    /// Preset TTLs plus the record's current TTL when it is not a preset, so editing a
    /// record with e.g. TTL 600 does not show a blank picker (or silently change it).
    private var ttlOptions: [(Int, String)] {
        var options = [(1, "Auto"), (120, "2 min"), (300, "5 min"), (3600, "1 hr"), (86400, "1 day")]
        if !options.contains(where: { $0.0 == ttl }) {
            options.append((ttl, "\(ttl)s"))
            options.sort { $0.0 < $1.0 }
        }
        return options
    }

    private var hasUnsavedChanges: Bool {
        if let record = existingRecord {
            return submittedName != record.name ||
                content != (record.content ?? "") ||
                proxied != (record.proxied ?? false) ||
                ttl != record.ttl ||
                comment != (record.comment ?? "") ||
                tagsText != (record.tags ?? []).joined(separator: ", ") ||
                priority != String(record.priority ?? 10) ||
                srvWeight != String(record.data?.weight ?? 1) ||
                srvPort != String(record.data?.port ?? 443) ||
                srvTarget != (record.data?.target ?? "") ||
                caaFlags != String(record.data?.flags ?? 0) ||
                caaTag != (record.data?.tag ?? "issue") ||
                caaValue != (record.data?.value ?? "") ||
                httpsTarget != initialHTTPSTarget ||
                httpsParams != initialHTTPSParams ||
                structuredValues != initialStructuredValues
        } else {
            return !name.isEmpty || !content.isEmpty || !comment.isEmpty || !tagsText.isEmpty ||
                !srvTarget.isEmpty || !caaValue.isEmpty ||
                structuredValues.values.contains { !$0.isEmpty }
        }
    }

    /// HTTPS/SVCB content is "<priority> <target> <params>"; parsed in `init` for editing.
    private let initialHTTPSTarget: String
    private let initialHTTPSParams: String

    /// Save needs the fields Cloudflare requires for the type, not just a name.
    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !isSaving else { return false }
        switch type {
        case "SRV": return !srvService.isEmpty && !srvTarget.isEmpty
        case "CAA": return !caaValue.isEmpty
        case "HTTPS", "SVCB": return !httpsTarget.isEmpty
        default:
            return structuredFields.isEmpty
                ? !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                : structuredFields.allSatisfy { $0.allowsEmpty || !(structuredValues[$0] ?? "").isEmpty }
        }
    }

    init(viewModel: DNSRecordsViewModel, existingRecord: DNSRecord? = nil) {
        self.viewModel = viewModel
        self.existingRecord = existingRecord

        var initialValues: [DNSStructuredRecordField: String] = [:]
        if let record = existingRecord, DNSStructuredRecordField.isStructured(record.type), let data = record.data {
            initialValues = data.formValues(for: record.type)
        }
        self.initialStructuredValues = initialValues
        _structuredValues = State(initialValue: initialValues)
        // Parse "<priority> <target> <params>" so editing keeps the real values instead
        // of overwriting them with the create-form defaults.
        var parsedTarget = "."
        var parsedParams = "alpn=\"h3,h2\" port=443"
        if let record = existingRecord, record.type == "HTTPS" || record.type == "SVCB",
           let content = record.content {
            let parts = content.split(separator: " ", maxSplits: 2).map(String.init)
            if parts.count >= 2 { parsedTarget = parts[1] }
            if parts.count >= 3 { parsedParams = parts[2] }
            if parts.count == 1, Int(parts[0]) == nil { parsedTarget = parts[0] }
        }
        self.initialHTTPSTarget = parsedTarget
        self.initialHTTPSParams = parsedParams
        _httpsTarget = State(initialValue: parsedTarget)
        _httpsParams = State(initialValue: parsedParams)

        if let record = existingRecord {
            _type = State(initialValue: record.type)
            _name = State(initialValue: record.name)
            _content = State(initialValue: record.content ?? "")
            _proxied = State(initialValue: record.proxied ?? false)
            _ttl = State(initialValue: record.ttl)
            _comment = State(initialValue: record.comment ?? "")
            _tagsText = State(initialValue: (record.tags ?? []).joined(separator: ", "))

            if let prio = record.priority {
                _priority = State(initialValue: String(prio))
            }

            if record.type == "SRV" {
                // Cloudflare keeps service/protocol only in the record name (_sip._tcp.host).
                let parts = SRVRecordName.split(record.name)
                _name = State(initialValue: parts.host)
                _srvService = State(initialValue: parts.service ?? record.data?.service ?? "")
                _srvProto = State(initialValue: parts.proto ?? record.data?.proto ?? "_tcp")
            }
            if record.type == "SRV", let data = record.data {
                if let weight = data.weight { _srvWeight = State(initialValue: String(weight)) }
                if let port = data.port { _srvPort = State(initialValue: String(port)) }
                _srvTarget = State(initialValue: data.target ?? "")
            }
            if record.type == "CAA", let data = record.data {
                if let flags = data.flags { _caaFlags = State(initialValue: String(flags)) }
                _caaTag = State(initialValue: data.tag ?? "issue")
                _caaValue = State(initialValue: data.value ?? "")
            }
        }
    }

    private var isEditing: Bool { existingRecord != nil }

    /// The record name sent to Cloudflare. SRV puts `_service._proto` in front of the host name.
    private var submittedName: String {
        type == "SRV" ? SRVRecordName.compose(service: srvService, proto: srvProto, name: name) : name
    }

    private var tier: PlanTier { planStore.tier(for: viewModel.zoneId) }

    /// DNS record tags: a Free zone has a quota of 0 (live API, 2026-12-25: Code 9300
    /// "DNS record has 1 tags, exceeding the quota of 0"). Comments work on Free.
    private var tagsUnavailable: Bool { tier == .free }

    /// Proxied records always get TTL Auto: Cloudflare answers a PUT with `ttl 300, proxied true`
    /// with `ttl 1` (live API, 2026-12-25).
    private var ttlIsAutomatic: Bool { isProxySupported && proxied }

    private var structuredFields: [DNSStructuredRecordField] {
        DNSStructuredRecordField.fields(for: type)
    }

    private func structuredBinding(_ field: DNSStructuredRecordField) -> Binding<String> {
        Binding(
            get: { structuredValues[field] ?? "" },
            set: { structuredValues[field] = $0 }
        )
    }

    var isProxySupported: Bool {
        type == "A" || type == "AAAA" || type == "CNAME" || type == "HTTPS" || type == "SVCB"
    }

    var body: some View {
        NavigationStack {
            Form {
                recordSection
                configurationSection
                tagsSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existingRecord == nil ? LocalizedStringKey("Add Record") : LocalizedStringKey("Edit Record"))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasUnsavedChanges {
                            showingDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                    .font(.body)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await saveRecord()
                        }
                    }
                    .font(.body.weight(.semibold))
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(hasUnsavedChanges && !isSaving)
            .confirmationDialog(
                "Discard Changes?",
                isPresented: $showingDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard Changes", role: .destructive) {
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("Are you sure you want to discard your unsaved DNS record changes?")
            }
            .savingOverlay(isPresented: isSaving)
        }
    }
}

// MARK: - Sections

extension DNSRecordFormView {
    @ViewBuilder
    private var recordSection: some View {
        Section {
            if isEditing {
                // Cloudflare no longer allows changing a record's type through the API.
                LabeledValueRow(title: "Type", value: type, isTechnical: true)
            } else {
                Picker("Type", selection: $type) {
                    ForEach(recordTypes, id: \.self) { t in
                        Text(verbatim: t).tag(t)
                    }
                }
                .selectableMenuValue()
                .onChange(of: type) { _ in
                    if !isProxySupported {
                        proxied = false
                    }
                }
            }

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
                } else if let first = structuredFields.first {
                    focusedField = .structured(first)
                } else {
                    focusedField = .content
                }
            }

            if type == "SRV" {
                LabeledFormField(
                    title: "Service", text: $srvService,
                    prompt: String(localized: "e.g. _sip"), keyboard: .asciiCapable, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .srvService)
                .onSubmit { focusedField = .priority }
                Picker("Protocol", selection: $srvProto) {
                    Text(verbatim: "_tcp").tag("_tcp")
                    Text(verbatim: "_udp").tag("_udp")
                    Text(verbatim: "_tls").tag("_tls")
                }
                .selectableMenuValue()
                LabeledFormField(
                    title: "Priority", text: $priority,
                    prompt: String(localized: "e.g. 10"), keyboard: .numberPad, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .priority)
                .onSubmit { focusedField = .srvWeight }
                LabeledFormField(
                    title: "Weight", text: $srvWeight,
                    prompt: String(localized: "e.g. 5"), keyboard: .numberPad, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .srvWeight)
                .onSubmit { focusedField = .srvPort }
                LabeledFormField(
                    title: "Port", text: $srvPort,
                    prompt: String(localized: "e.g. 443"), keyboard: .numberPad, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .srvPort)
                .onSubmit { focusedField = .srvTarget }
                LabeledFormField(
                    title: "Target", text: $srvTarget,
                    prompt: String(localized: "e.g. example.com"), keyboard: .URL, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .srvTarget)
                .onSubmit { focusedField = .comment }
                LabeledValueRow(
                    title: "Record Name",
                    value: SRVRecordName.compose(service: srvService, proto: srvProto, name: name.isEmpty ? "@" : name),
                    isTechnical: true
                )
            } else if type == "CAA" {
                LabeledFormField(
                    title: "Flags", text: $caaFlags,
                    prompt: String(localized: "e.g. 0"), keyboard: .numberPad, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .caaFlags)
                Picker("Tag", selection: $caaTag) {
                    Text(verbatim: "issue").tag("issue")
                    Text(verbatim: "issuewild").tag("issuewild")
                    Text(verbatim: "iodef").tag("iodef")
                }
                .selectableMenuValue()
                LabeledFormField(
                    title: "Value", text: $caaValue,
                    prompt: String(localized: "e.g. letsencrypt.org"), keyboard: .URL, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .caaValue)
                .onSubmit { focusedField = .comment }
            } else if type == "HTTPS" || type == "SVCB" {
                LabeledFormField(
                    title: "Priority", text: $priority,
                    prompt: String(localized: "e.g. 1"), keyboard: .numberPad, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .priority)
                LabeledFormField(
                    title: "Target", text: $httpsTarget,
                    prompt: String(localized: "e.g. . or domain.com"), keyboard: .URL, isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .httpsTarget)
                LabeledFormField(
                    title: "Value / Params", text: $httpsParams,
                    prompt: String(localized: "e.g. alpn=\"h3,h2\" port=443"), isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .httpsParams)
                .onSubmit { focusedField = .comment }
            } else if !structuredFields.isEmpty {
                ForEach(structuredFields, id: \.self) { field in
                    structuredFieldRow(field)
                }
            } else {
                LabeledFormField(
                    title: "Content", text: $content,
                    prompt: String(localized: "e.g. 192.0.2.1"),
                    keyboard: type == "A" || type == "AAAA" ? .numbersAndPunctuation : .URL,
                    isTechnical: true
                )
                .submitLabel(.next)
                .focused($focusedField, equals: .content)
                .onSubmit {
                    if type == "MX" {
                        focusedField = .priority
                    } else {
                        focusedField = .comment
                    }
                }
            }
        } header: {
            Text("Record Details")
        } footer: {
            if isEditing {
                FeatureFooter(text: "The record type can't be changed. To use a different type, delete this record and create a new one.")
            }
        }
    }

    @ViewBuilder
    private var configurationSection: some View {
        Section {
            if type == "MX" || type == "URI" {
                LabeledFormField(title: "Priority", text: $priority, keyboard: .numberPad, isTechnical: true)
                    .submitLabel(.next)
                    .focused($focusedField, equals: .priority)
                    .onSubmit { focusedField = .comment }
            }

            if isProxySupported {
                FeatureToggleRow(
                    title: "Proxy Status", icon: AppSymbol.cloud,
                    settingId: nil,
                    isOn: proxied,
                    subtitle: proxied ? Text("Accelerated & Protected by Cloudflare") : Text("Bypasses Cloudflare proxy")
                ) { proxied = $0 }
            }

            Picker("TTL", selection: $ttl) {
                ForEach(ttlOptions, id: \.0) { option in
                    Text(LocalizedStringKey(option.1)).tag(option.0)
                }
            }
            .selectableMenuValue()
            .disabled(ttlIsAutomatic)
        } header: {
            Text("Configuration")
        } footer: {
            if ttlIsAutomatic {
                FeatureFooter(text: "Cloudflare manages the TTL of proxied records automatically.")
            }
        }
        .onChange(of: proxied) { isProxied in
            if isProxied && isProxySupported { ttl = 1 }
        }
    }

    @ViewBuilder
    private var tagsSection: some View {
        Section(header: Text("Tags & Comments (Optional)"), footer: tagsFooter) {
            LabeledFormField(
                title: "Tags", text: $tagsText,
                prompt: String(localized: "comma separated, e.g. prod, api"), isTechnical: true
            )
            .submitLabel(.next)
            .focused($focusedField, equals: .tags)
            .onSubmit { focusedField = .comment }
            .disabled(tagsUnavailable && tagsText.isEmpty)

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

        PlanAwareErrorSection(message: errorMessage)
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
                focusedField = type == "URI" ? FocusField.priority : FocusField.comment
            }
        }
    }

    @ViewBuilder
    private var tagsFooter: some View {
        if tagsUnavailable {
            FeatureFooter(text: "Record tags are not included in the Free plan (quota 0). Comments are available.")
        }
    }

    private func saveRecord() async {
        if type == "A" {
            if IPv4Address(content) == nil {
                errorMessage = String(localized: "Invalid IPv4 address format.")
                HapticManager.notification(.error)
                return
            }
        } else if type == "AAAA" {
            if IPv6Address(content) == nil {
                errorMessage = String(localized: "Invalid IPv6 address format.")
                HapticManager.notification(.error)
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
                target: srvTarget
            )
            finalContent = nil
            finalPriority = srvPriority
        } else if type == "CAA" {
            payloadData = DNSRecordData(
                flags: Int(caaFlags) ?? 0,
                tag: caaTag,
                value: caaValue
            )
            finalContent = nil
        } else if type == "HTTPS" || type == "SVCB" {
            let httpsPriority = Int(priority) ?? 1
            finalPriority = httpsPriority
            finalContent = "\(httpsPriority) \(httpsTarget) \(httpsParams)".trimmingCharacters(in: .whitespaces)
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

        let tagsList = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let payload = DNSRecordPayload(
            type: type,
            name: submittedName.trimmingCharacters(in: .whitespacesAndNewlines),
            content: finalContent?.trimmingCharacters(in: .whitespacesAndNewlines),
            ttl: ttlIsAutomatic ? 1 : ttl,
            proxied: isProxySupported ? proxied : nil,
            priority: finalPriority,
            comment: comment.isEmpty ? nil : comment,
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
