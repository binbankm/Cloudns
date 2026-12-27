import Foundation

// MARK: - DNSStructuredRecordField

// Field definitions for record types that Cloudflare stores as a structured `data` object.
// Source: https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/edit/

enum DNSStructuredRecordField: String, CaseIterable, Hashable, Sendable {
    case usage, selector, matchingType, certificate
    case algorithm, fingerprintType, fingerprint
    case keyTag, digestType, digest
    case certificateType
    case flags, protocolNumber, publicKey
    case order, preference, naptrFlags, service, regex, replacement
    case target, weight

    /// Record types edited through this structured form, with fields in the order Cloudflare's dashboard shows them.
    static func fields(for recordType: String) -> [DNSStructuredRecordField] {
        switch recordType {
        case "TLSA", "SMIMEA": return [.usage, .selector, .matchingType, .certificate]
        case "SSHFP": return [.algorithm, .fingerprintType, .fingerprint]
        case "DS": return [.keyTag, .algorithm, .digestType, .digest]
        case "CERT": return [.certificateType, .keyTag, .algorithm, .certificate]
        case "DNSKEY": return [.flags, .protocolNumber, .algorithm, .publicKey]
        case "NAPTR": return [.order, .preference, .naptrFlags, .service, .regex, .replacement]
        case "URI": return [.target, .weight]
        default: return []
        }
    }

    static func isStructured(_ recordType: String) -> Bool {
        !fields(for: recordType).isEmpty
    }

    /// Inclusive numeric range from the API reference, or nil for text fields.
    var numericRange: ClosedRange<Int>? {
        switch self {
        case .usage, .selector, .matchingType, .algorithm, .fingerprintType, .digestType, .protocolNumber:
            return 0 ... 255
        case .keyTag, .certificateType, .flags, .order, .preference, .weight:
            return 0 ... 65_535
        case .certificate, .fingerprint, .digest, .publicKey, .naptrFlags, .service, .regex, .replacement, .target:
            return nil
        }
    }

    /// NAPTR flags, service and regexp may legitimately be empty strings.
    var allowsEmpty: Bool {
        self == .naptrFlags || self == .service || self == .regex
    }

    var title: String {
        switch self {
        case .usage: return String(localized: "Usage")
        case .selector: return String(localized: "Selector")
        case .matchingType: return String(localized: "Matching Type")
        case .certificate: return String(localized: "Certificate")
        case .algorithm: return String(localized: "Algorithm")
        case .fingerprintType: return String(localized: "Fingerprint Type")
        case .fingerprint: return String(localized: "Fingerprint")
        case .keyTag: return String(localized: "Key Tag")
        case .digestType: return String(localized: "Digest Type")
        case .digest: return String(localized: "Digest")
        case .certificateType: return String(localized: "Certificate Type")
        case .flags, .naptrFlags: return String(localized: "Flags")
        case .protocolNumber: return String(localized: "Protocol")
        case .publicKey: return String(localized: "Public Key")
        case .order: return String(localized: "Processing Order")
        case .preference: return String(localized: "Preference")
        case .service: return String(localized: "Service")
        case .regex: return String(localized: "Regex")
        case .replacement: return String(localized: "Replacement")
        case .target: return String(localized: "Target")
        case .weight: return String(localized: "Weight")
        }
    }

    /// Example values (not localized: they are literal record syntax).
    var placeholder: String {
        switch self {
        case .usage: return "3"
        case .selector: return "1"
        case .matchingType: return "1"
        case .certificate: return "e3b0c44298fc1c14…"
        case .algorithm: return "13"
        case .fingerprintType: return "2"
        case .fingerprint: return "123456789abcdef6…"
        case .keyTag: return "2371"
        case .digestType: return "2"
        case .digest: return "1F987CC6583E9299…"
        case .certificateType: return "1"
        case .flags: return "257"
        case .protocolNumber: return "3"
        case .publicKey: return "mdsswUyr3DPW132mOi8V9xESWE8jTo0d…"
        case .order: return "100"
        case .preference: return "10"
        case .naptrFlags: return "S"
        case .service: return "SIP+D2U"
        case .regex: return "!^.*$!sip:info@example.com!"
        case .replacement: return "."
        case .target: return "https://example.com/"
        case .weight: return "1"
        }
    }

    var isNumeric: Bool { numericRange != nil }
}

enum DNSStructuredRecordError: LocalizedError, Equatable {
    case missing(String)
    case outOfRange(String, ClosedRange<Int>)

    var errorDescription: String? {
        switch self {
        case .missing(let field):
            return String(localized: "\(field) is required.")
        case .outOfRange(let field, let range):
            return String(localized: "\(field) must be a whole number from \(range.lowerBound) to \(range.upperBound).")
        }
    }
}

extension DNSRecordData {
    /// Builds the API `data` object for a structured record type from raw form input.
    static func structured(type recordType: String, values: [DNSStructuredRecordField: String]) throws -> DNSRecordData {
        var data = DNSRecordData()
        for field in DNSStructuredRecordField.fields(for: recordType) {
            let raw = (values[field] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty && !field.allowsEmpty {
                throw DNSStructuredRecordError.missing(field.title)
            }
            if let range = field.numericRange {
                guard let number = Int(raw), range.contains(number) else {
                    throw DNSStructuredRecordError.outOfRange(field.title, range)
                }
                data.setNumber(number, for: field)
            } else {
                data.setText(raw, for: field)
            }
        }
        return data
    }

    /// Raw form values for the fields of a structured record type, used to prefill the editor.
    func formValues(for recordType: String) -> [DNSStructuredRecordField: String] {
        var result: [DNSStructuredRecordField: String] = [:]
        for field in DNSStructuredRecordField.fields(for: recordType) {
            if let text = text(for: field) {
                result[field] = text
            } else if let number = number(for: field) {
                result[field] = String(number)
            }
        }
        return result
    }

    private mutating func setNumber(_ number: Int, for field: DNSStructuredRecordField) {
        switch field {
        case .usage: usage = number
        case .selector: selector = number
        case .matchingType: matchingType = number
        case .algorithm: algorithm = number
        case .fingerprintType, .certificateType: subtype = number
        case .keyTag: keyTag = number
        case .digestType: digestType = number
        case .flags: flags = number
        case .protocolNumber: protocolNumber = number
        case .order: order = number
        case .preference: preference = number
        case .weight: weight = number
        default: break
        }
    }

    private mutating func setText(_ text: String, for field: DNSStructuredRecordField) {
        switch field {
        case .certificate: certificate = text
        case .fingerprint: fingerprint = text
        case .digest: digest = text
        case .publicKey: publicKey = text
        case .naptrFlags: textFlags = text
        case .service: service = text
        case .regex: regex = text
        case .replacement: replacement = text
        case .target: target = text
        default: break
        }
    }

    private func number(for field: DNSStructuredRecordField) -> Int? {
        switch field {
        case .usage: return usage
        case .selector: return selector
        case .matchingType: return matchingType
        case .algorithm: return algorithm
        case .fingerprintType, .certificateType: return subtype
        case .keyTag: return keyTag
        case .digestType: return digestType
        case .flags: return flags
        case .protocolNumber: return protocolNumber
        case .order: return order
        case .preference: return preference
        case .weight: return weight
        default: return nil
        }
    }

    private func text(for field: DNSStructuredRecordField) -> String? {
        switch field {
        case .certificate: return certificate
        case .fingerprint: return fingerprint
        case .digest: return digest
        case .publicKey: return publicKey
        case .naptrFlags: return textFlags
        case .service: return service
        case .regex: return regex
        case .replacement: return replacement
        case .target: return target
        default: return nil
        }
    }
}
