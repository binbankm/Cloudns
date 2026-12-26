import SwiftUI
import UniformTypeIdentifiers

// MARK: - DNSRecordRowView

struct DNSRecordRowView: View {
    let record: DNSRecord
    var onToggleProxy: (() -> Void)?

    /// Fixed type-badge column, so record names (and the content under them) start at the
    /// same x on every row whether the type is "A" or "CNAME".
    @ScaledMetric(relativeTo: .caption2) private var typeColumnWidth: CGFloat = 56

    private var recordTypeColor: Color {
        switch record.type.uppercased() {
        case "A", "AAAA": return .blue
        case "CNAME": return .green
        case "TXT": return .purple
        case "MX": return .orange
        case "NS", "CAA", "SRV": return .teal
        default: return .indigo
        }
    }

    private var contentText: Text {
        if let content = record.content, !content.isEmpty {
            if let priority = record.priority {
                return Text(verbatim: "\(priority)  \(content)")
            }
            return Text(verbatim: content)
        }
        if let data = record.data {
            // SRV / CAA / URI etc. carry their value in `data`, not `content`.
            let parts = [data.priority.map(String.init), data.weight.map(String.init),
                         data.port.map(String.init), data.target,
                         data.tag, data.value].compactMap { $0 }
            if !parts.isEmpty { return Text(verbatim: parts.joined(separator: "  ")) }
            return Text("Advanced Record Data")
        }
        return Text("No content")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: LayoutSpacing.iconText) {
                Text(verbatim: record.type)
                    .categoryBadge(color: recordTypeColor)
                    .frame(width: typeColumnWidth, alignment: .leading)

                Text(verbatim: record.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if record.proxiable == true {
                    Button {
                        HapticManager.selection()
                        onToggleProxy?()
                    } label: {
                        proxyBadge
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(record.proxied == true ? Text("Cloudflare Proxy Enabled") : Text("Cloudflare Proxy Disabled"))
                    .accessibilityHint("Double tap to toggle proxy status between Proxied and DNS Only")
                } else {
                    dnsOnlyBadge
                }
            }

            HStack(alignment: .top) {
                contentText
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                Spacer()

                Text(record.ttl == 1 ? LocalizedStringKey("Auto") : "\(record.ttl)s")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, typeColumnWidth + LayoutSpacing.iconText)

            if let comment = record.comment, !comment.isEmpty {
                Text(verbatim: comment)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, typeColumnWidth + LayoutSpacing.iconText)
            }

            if let tags = record.tags, !tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(tags, id: \.self) { tag in
                        Text(verbatim: "#\(tag)")
                            .capsuleBadge(.accent)
                    }
                }
                .padding(.leading, typeColumnWidth + LayoutSpacing.iconText)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var proxyBadge: some View {
        if record.proxied == true {
            CapsuleBadge("Proxied", tone: .warning, systemImage: AppSymbol.cloud)
        } else {
            dnsOnlyBadge
        }
    }

    private var dnsOnlyBadge: some View {
        CapsuleBadge("DNS Only", tone: .neutral, systemImage: AppSymbol.dnsOnly)
    }
}
