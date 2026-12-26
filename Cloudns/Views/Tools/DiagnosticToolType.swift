import SwiftUI

// MARK: - Diagnostic tools

extension NetworkToolsView {
    /// The ten on-device diagnostics tools. Names, symbols and pages are shared by the Tools tab and
    /// the dashboard shortcuts so both always look the same.
    enum DiagnosticToolType: String, Identifiable, CaseIterable {
        case cfTrace
        case dnsDig
        case httpHeader
        case certInspect
        case dnsPropagation
        case edgeLatency
        case ipLookup
        case whois
        case cfIpRanges
        case cidrCalc

        var id: String { rawValue }

        /// Shown when nothing has been opened yet (dashboard shortcuts, "Recently Used").
        static let defaultShortcuts: [DiagnosticToolType] = [.dnsDig, .certInspect, .cfTrace, .whois]

        var title: LocalizedStringResource {
            switch self {
            case .cfTrace: return "Edge Trace"
            case .dnsDig: return "DNS Dig"
            case .httpHeader: return "HTTP & Cache Inspector"
            case .certInspect: return "SSL Check"
            case .dnsPropagation: return "Global DNS Propagation"
            case .edgeLatency: return "Latency Test"
            case .ipLookup: return "IP / ASN"
            case .whois: return "WHOIS"
            case .cfIpRanges: return "Cloudflare IP Ranges"
            case .cidrCalc: return "CIDR Calc"
            }
        }

        /// One-line description under the name on a tool card.
        var summary: LocalizedStringResource {
            switch self {
            case .cfTrace: return "PoP and route trace"
            case .dnsDig: return "DNSSEC check and benchmark"
            case .httpHeader: return "CF-Ray and cache status"
            case .certInspect: return "Chain and expiry countdown"
            case .dnsPropagation: return "6 public resolvers"
            case .edgeLatency: return "Packet loss and jitter"
            case .ipLookup: return "Anycast and ASN lookup"
            case .whois: return "Registrar and expiry"
            case .cfIpRanges: return "Official CIDRs and export"
            case .cidrCalc: return "Masks and host ranges"
            }
        }

        /// English search words; the localized name and summary are searched as well.
        var searchKeywords: String {
            switch self {
            case .cfTrace: return "trace cdn cgi pop datacenter route ip"
            case .dnsDig: return "dns dig rfc 1.1.1.1 resolve benchmark dnssec"
            case .httpHeader: return "http cache cf ray header timing status inspect"
            case .certInspect: return "ssl tls cert certificate chain san expiration"
            case .dnsPropagation: return "propagation worldwide global dns probe resolve"
            case .edgeLatency: return "ping latency jitter speed packet loss timing"
            case .ipLookup: return "ip asn anycast isp geo location country"
            case .whois: return "whois rdap registrar domain expiry nameservers"
            case .cfIpRanges: return "ip ranges cidr ipv4 ipv6 official firewall"
            case .cidrCalc: return "cidr subnet mask network ip calculator hosts"
            }
        }

        var icon: String {
            switch self {
            case .cfTrace: return AppSymbol.Tool.trace
            case .dnsDig: return AppSymbol.Tool.dig
            case .httpHeader: return AppSymbol.Tool.httpHeaders
            case .certInspect: return AppSymbol.Tool.certificate
            case .dnsPropagation: return AppSymbol.Tool.propagation
            case .edgeLatency: return AppSymbol.Tool.latency
            case .ipLookup: return AppSymbol.Tool.ipLookup
            case .whois: return AppSymbol.Tool.whois
            case .cfIpRanges: return AppSymbol.Tool.ipRanges
            case .cidrCalc: return AppSymbol.Tool.cidr
            }
        }

        var group: DiagnosticToolGroup {
            switch self {
            case .cfTrace, .dnsDig, .httpHeader, .certInspect: return .edge
            case .dnsPropagation, .edgeLatency: return .probing
            case .ipLookup, .whois, .cfIpRanges, .cidrCalc: return .ipRouting
            }
        }

        @ViewBuilder
        @MainActor
        var destinationView: some View {
            switch self {
            case .cfTrace: CFTraceToolView()
            case .dnsDig: DNSDigToolView()
            case .httpHeader: HTTPHeaderInspectorView()
            case .certInspect: CertInspectToolView()
            case .dnsPropagation: DNSPropagationView()
            case .edgeLatency: EdgeLatencyTestView()
            case .ipLookup: IPLookupToolView()
            case .whois: WhoisToolView()
            case .cfIpRanges: CFIpRangesToolView()
            case .cidrCalc: CIDRCalculatorView()
            }
        }

        /// IDs, English keywords, localized name and summary, lowercased, for the search field.
        var searchableText: String {
            [id, searchKeywords, String(localized: title), String(localized: summary)].joined(separator: " ").lowercased()
        }

        /// Tools whose name, summary or keywords contain every word of `query`; every tool for
        /// an empty query.
        static func matching(_ query: String) -> [DiagnosticToolType] {
            let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { return allCases }
            return allCases.filter { tool in
                words.allSatisfy { tool.searchableText.contains($0) }
            }
        }

        /// Dashboard shortcuts: the four most recently used tools, filled up with the defaults.
        static func shortcuts(from log: ToolUsageLog, limit: Int = 4) -> [DiagnosticToolType] {
            tools(from: log.recent(limit: limit, fillingWith: defaultShortcuts.map(\.id)))
        }

        /// Turns stored IDs back into tools, dropping unknown ones.
        static func tools(from ids: [String]) -> [DiagnosticToolType] {
            ids.compactMap(DiagnosticToolType.init(rawValue:))
        }
    }

    /// The three sections of the Tools tab.
    enum DiagnosticToolGroup: CaseIterable, Identifiable {
        case edge
        case probing
        case ipRouting

        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .edge: return "Edge Diagnostics"
            case .probing: return "Global Connectivity & Probing"
            case .ipRouting: return "IP & Routing Utilities"
            }
        }

        var tools: [DiagnosticToolType] {
            DiagnosticToolType.allCases.filter { $0.group == self }
        }
    }
}

// MARK: - Tool page with usage tracking

/// A tool's page; opening it is noted in the local usage log for "Recently Used".
struct TrackedToolDestination: View {
    let tool: NetworkToolsView.DiagnosticToolType

    var body: some View {
        tool.destinationView
            .onAppear { ToolUsageStore.shared.record(tool.id) }
    }
}

// MARK: - Tool page header

/// Top of every tool page, in the feature-page template shape: one collapsible hint line
/// (summary, expanding to the full explanation) instead of a big icon + title block, so the
/// input card starts right away. Same shape on all ten tools.
struct ToolHeaderSection: View {
    let tool: NetworkToolsView.DiagnosticToolType
    let detail: LocalizedStringKey

    var body: some View {
        FeatureHintSection(summary: LocalizedStringKey(tool.summary.key), detail: detail)
    }
}

// MARK: - Tool shortcuts

/// A row of up to four tools as icon + name (dashboard "Tools", Tools tab "Recently Used").
struct ToolShortcutRow: View {
    let tools: [NetworkToolsView.DiagnosticToolType]

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(tools) { tool in
                NavigationLink {
                    TrackedToolDestination(tool: tool)
                } label: {
                    ToolShortcutLabel(icon: tool.icon, title: Text(tool.title))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .adaptiveCardSurface()
    }
}

/// Icon over a short name; the same look wherever a tool is offered as a shortcut.
struct ToolShortcutLabel: View {
    let icon: String
    let title: Text

    var body: some View {
        VStack(spacing: 6) {
            ListRowIcon(icon: icon, style: .tile)
            title
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget)
        .contentShape(Rectangle())
        .hoverEffect(.lift)
        .accessibilityElement(children: .combine)
    }
}
