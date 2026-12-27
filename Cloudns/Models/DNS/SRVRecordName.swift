import Foundation

// MARK: - SRV record name

/// SRV records carry the service and protocol in the record name (`_sip._tcp.host`).
///
/// Tested on a live Free zone (2026-12-25): Cloudflare ignores `data.service`, `data.proto` and `data.name`
/// (the created record was named `host.zone`, without `_sip._tcp.`), and returns only
/// `priority/weight/port/target` in `data`. So the app composes the name itself and splits it again when editing.
enum SRVRecordName {
    /// Adds the leading underscore when missing (`sip` → `_sip`).
    static func label(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !trimmed.isEmpty else { return "" }
        return trimmed.hasPrefix("_") ? trimmed : "_" + trimmed
    }

    /// Record name to send: `_service._proto.name`. `@` or an empty name gives `_service._proto` (zone apex).
    /// A name that already starts with the same service and protocol is left unchanged.
    static func compose(service: String, proto: String, name: String) -> String {
        let serviceLabel = label(service)
        let protoLabel = label(proto)
        let host = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = [serviceLabel, protoLabel].filter { !$0.isEmpty }.joined(separator: ".")
        guard !prefix.isEmpty else { return host }
        if host.isEmpty || host == "@" { return prefix }
        if host.lowercased() == prefix.lowercased() || host.lowercased().hasPrefix(prefix.lowercased() + ".") {
            return host
        }
        return prefix + "." + host
    }

    /// Splits `_sip._tcp.host.example.com` into `("_sip", "_tcp", "host.example.com")`.
    /// Names without two leading underscore labels are returned unchanged with nil service/protocol.
    static func split(_ name: String) -> (service: String?, proto: String?, host: String) {
        let labels = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2, labels[0].hasPrefix("_"), labels[1].hasPrefix("_") else {
            return (nil, nil, name)
        }
        let rest = labels.dropFirst(2).joined(separator: ".")
        return (labels[0], labels[1], rest.isEmpty ? "@" : rest)
    }
}
