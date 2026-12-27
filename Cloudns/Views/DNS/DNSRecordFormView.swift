import Network
import SwiftUI

// MARK: - DNSRecordFormView

// Apple HIG Compliant DNS Record Creation and Editing Form

struct DNSRecordFormView: View {
    @Environment(\.dismiss) var dismiss

    let viewModel: DNSRecordsViewModel
    let existingRecord: DNSRecord? // If nil, we are creating a new record

    @State var type: String = "A"
    @State var name: String = ""
    @State var content: String = ""
    @State var proxied: Bool = false
    @State var ttl: Int = 1 // 1 means Auto in Cloudflare
    @State var priority: String = "10" // Used for MX, SRV, URI, HTTPS
    @State var comment: String = ""
    @State var tagsText: String = ""

    // SRV specific
    @State var srvService: String = "_sip"
    @State var srvProto: String = "_tcp"
    @State var srvWeight: String = "1"
    @State var srvPort: String = "443"
    @State var srvTarget: String = ""

    // CAA specific
    @State var caaFlags: String = "0"
    @State var caaTag: String = "issue"
    @State var caaValue: String = ""

    // HTTPS / SVCB specific
    @State var httpsTarget: String = "."
    @State var httpsParams: String = "alpn=\"h3,h2\" port=443"

    // TLSA / SMIMEA / SSHFP / DS / CERT / DNSKEY / NAPTR / URI (submitted as `data`)
    @State var structuredValues: [DNSStructuredRecordField: String] = [:]
    let initialStructuredValues: [DNSStructuredRecordField: String]

    @State var isSaving = false
    @ObservedObject private var planStore = ZonePlanStore.shared
    @State var errorMessage: String?
    @State var showingDiscardConfirmation = false

    enum FocusField: Hashable {
        case name, content, comment, tags, priority, srvService, srvPort, srvWeight, srvTarget, caaFlags, caaValue, httpsTarget, httpsParams
        case structured(DNSStructuredRecordField)
    }

    @FocusState var focusedField: FocusField?

    let recordTypes = [
        "A", "AAAA", "CNAME", "HTTPS", "SVCB", "TXT", "MX", "NS", "SRV", "CAA",
        "PTR", "CERT", "DNSKEY", "DS", "NAPTR", "SMIMEA", "SSHFP", "TLSA", "URI"
    ]
    /// Preset TTLs plus the record's current TTL when it is not a preset, so editing a
    /// record with e.g. TTL 600 does not show a blank picker (or silently change it).
    var ttlOptions: [(Int, String)] {
        var options = [(1, "Auto"), (120, "2 minutes"), (300, "5 minutes"), (3600, "1 hour"), (86400, "1 day")]
        if !options.contains(where: { $0.0 == ttl }) {
            options.append((ttl, "\(ttl)s"))
            options.sort { $0.0 < $1.0 }
        }
        return options
    }

    var hasUnsavedChanges: Bool {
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
            // Every control counts: changing only the type, proxy, TTL or a
            // type-specific field must not swipe away without the discard prompt.
            return type != "A" || proxied || ttl != 1 || priority != "10" ||
                !name.isEmpty || !content.isEmpty || !comment.isEmpty || !tagsText.isEmpty ||
                srvService != "_sip" || srvProto != "_tcp" || srvWeight != "1" || srvPort != "443" ||
                !srvTarget.isEmpty || caaFlags != "0" || caaTag != "issue" || !caaValue.isEmpty ||
                httpsTarget != initialHTTPSTarget || httpsParams != initialHTTPSParams ||
                structuredValues.values.contains { !$0.isEmpty }
        }
    }

    /// HTTPS/SVCB content is "<priority> <target> <params>"; parsed in `init` for editing.
    let initialHTTPSTarget: String
    let initialHTTPSParams: String

    /// Save needs the fields Cloudflare requires for the type, not just a name.
    var canSave: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        guard !trimmedName.isEmpty, !trimmedName.contains(where: { $0.isWhitespace }), !isSaving else { return false }
        func filled(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        // Numeric fields must parse in range; silently substituting a default
        // (priority 10, port 443) saved a different record than typed.
        func validInt(_ text: String, _ range: ClosedRange<Int>) -> Bool {
            Int(text.trimmingCharacters(in: .whitespaces)).map { range.contains($0) } ?? false
        }
        switch type {
        case "MX", "URI": guard validInt(priority, 0 ... 65_535) else { return false }
        case "SRV":
            guard validInt(priority, 0 ... 65_535), validInt(srvWeight, 0 ... 65_535),
                  validInt(srvPort, 1 ... 65_535) else { return false }
        case "CAA": guard validInt(caaFlags, 0 ... 255) else { return false }
        case "HTTPS", "SVCB": guard validInt(priority, 0 ... 65_535) else { return false }
        default: break
        }
        switch type {
        case "SRV": return filled(srvService) && filled(srvTarget)
        case "CAA": return filled(caaValue)
        case "HTTPS", "SVCB": return filled(httpsTarget)
        default:
            return structuredFields.isEmpty
                ? filled(content)
                : structuredFields.allSatisfy { $0.allowsEmpty || filled(structuredValues[$0] ?? "") }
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

    var isEditing: Bool { existingRecord != nil }

    /// The record name sent to Cloudflare. SRV puts `_service._proto` in front of the host name.
    var submittedName: String {
        type == "SRV" ? SRVRecordName.compose(service: srvService, proto: srvProto, name: name) : name
    }

    var tier: PlanTier { planStore.tier(for: viewModel.zoneId) }

    /// Next text field after the record fields: Tags sits above Comment on
    /// screen, so focus goes there first (unless it is plan-disabled).
    var tagsOrCommentField: FocusField {
        tagsUnavailable && tagsText.isEmpty ? .comment : .tags
    }

    /// DNS record tags: a Free zone has a quota of 0 (live API, 2026-12-25: Code 9300
    /// "DNS record has 1 tags, exceeding the quota of 0"). Comments work on Free.
    var tagsUnavailable: Bool { tier == .free }

    /// Proxied records always get TTL Auto: Cloudflare answers a PUT with `ttl 300, proxied true`
    /// with `ttl 1` (live API, 2026-12-25).
    var ttlIsAutomatic: Bool { isProxySupported && proxied }

    var structuredFields: [DNSStructuredRecordField] {
        DNSStructuredRecordField.fields(for: type)
    }

    func structuredBinding(_ field: DNSStructuredRecordField) -> Binding<String> {
        Binding(
            get: { structuredValues[field] ?? "" },
            set: { structuredValues[field] = $0 }
        )
    }

    /// Example matching the type, instead of an IPv4 example for TXT/CNAME/MX.
    var contentPrompt: String {
        switch type {
        case "A": return "192.0.2.1"
        case "AAAA": return "2001:db8::1"
        case "CNAME", "MX", "NS", "PTR": return "target.example.com"
        case "TXT": return "v=spf1 include:_spf.example.com ~all"
        default: return ""
        }
    }

    var isProxySupported: Bool {
        type == "A" || type == "AAAA" || type == "CNAME" || type == "HTTPS" || type == "SVCB"
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                PlanAwareErrorSection(message: errorMessage)
                recordSection
                configurationSection
                tagsSection
            }
            .keyboardDismissible()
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
                    .font(DesignTokens.Typography.body)
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        HapticManager.impact(.medium)
                        Task {
                            await saveRecord()
                        }
                    }
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                    .disabled(!canSave)
                }
            }
            .interactiveDismissDisabled(hasUnsavedChanges || isSaving)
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
