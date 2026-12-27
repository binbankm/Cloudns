import SwiftUI
import UniformTypeIdentifiers

// MARK: - DNSRecordRowView

/// One DNS record row: type badge, name over content, TTL and proxy state
/// on the right. Two lines per record with comfortable breathing room, so a
/// screenful still holds around ten records without feeling cramped.
struct DNSRecordRowView: View {
    let record: DNSRecord
    var onToggleProxy: (() -> Void)?

    /// Fixed type-badge column, so record names start at the same x on every
    /// row whether the type is "A" or "CNAME".
    @ScaledMetric(relativeTo: .caption2) private var typeColumnWidth: CGFloat = DesignTokens.Layout.dnsTypeColumnWidth

    /// Category color per record type, shared with the presets sheet so a
    /// type reads the same color before and after it is created.
    static func typeColor(for type: String) -> Color {
        switch type.uppercased() {
        case "A", "AAAA": return .blue
        case "CNAME": return .green
        case "TXT": return .purple
        case "MX": return .orange
        case "NS", "CAA", "SRV": return .teal
        default: return .indigo
        }
    }

    private var recordTypeColor: Color { Self.typeColor(for: record.type) }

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

    private var detailText: String? {
        let comment = record.comment.flatMap { $0.isEmpty ? nil : $0 }
        let tags = record.tags.flatMap { $0.isEmpty ? nil : $0.map { "#\($0)" }.joined(separator: " ") }
        let parts = [comment, tags].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.iconText) {
            // Frame first, badge second: the capsule itself fills the fixed
            // column, so every type badge has the same width and left edge
            // ("A" and "CNAME" alike) and the text is never clipped by it.
            Text(verbatim: record.type)
                .frame(width: min(typeColumnWidth, DesignTokens.Layout.dnsTypeColumnMaxWidth), alignment: .center)
                .categoryBadge(color: recordTypeColor)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                // The full name, shrinking slightly and wrapping to a second
                // line before it ever truncates mid-host.
                Text(verbatim: record.name)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    .allowsTightening(true)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
                    contentText
                        .font(DesignTokens.Typography.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                    ttlText
                        .font(DesignTokens.Typography.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                // Comment/tags on their own meta line, so a long TXT value
                // no longer truncates the comment away. TTL rides at the end
                // of the content line instead of forcing a third line.
                if let detailText {
                    Text(verbatim: detailText)
                        .font(DesignTokens.Typography.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: DesignTokens.Spacing.md)

            proxyControl
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
        .contentShape(Rectangle())
    }

    private var ttlText: Text {
        record.ttl == 1
            ? Text("TTL") + Text(verbatim: " ") + Text("Auto")
            : Text(verbatim: "TTL \(Self.ttlLabel(record.ttl))")
    }

    /// 300 -> "5m", 3600 -> "1h", 86400 -> "1d"; exact seconds otherwise.
    static func ttlLabel(_ ttl: Int) -> String {
        if ttl % 86_400 == 0 { return "\(ttl / 86_400)d" }
        if ttl % 3_600 == 0 { return "\(ttl / 3_600)h" }
        if ttl % 60 == 0 { return "\(ttl / 60)m" }
        return "\(ttl)s"
    }

    @ViewBuilder
    private var proxyControl: some View {
        if record.proxiable == true, let onToggleProxy {
            Button {
                HapticManager.selection()
                onToggleProxy()
            } label: {
                proxyIcon.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(record.proxied == true ? Text("Cloudflare Proxy Enabled") : Text("Cloudflare Proxy Disabled"))
            .accessibilityHint("Double tap to toggle proxy status between Proxied and DNS Only")
        } else {
            // Not proxiable, or display-only while selecting for batch delete.
            proxyIcon
                .accessibilityLabel(record.proxied == true ? Text("Cloudflare Proxy Enabled") : Text("DNS Only"))
        }
    }

    /// Proxy state as a single glyph (filled orange cloud = proxied, outline
    /// = DNS only) instead of a wide capsule that squeezed the record name.
    private var proxyIcon: some View {
        Image(systemName: record.proxied == true ? AppSymbol.cloud : AppSymbol.dnsOnly)
            .font(DesignTokens.Typography.body)
            .foregroundStyle(record.proxied == true ? StatusTone.warning.color : Color.secondary.opacity(DesignTokens.Opacity.secondary))
            .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
    }
}
