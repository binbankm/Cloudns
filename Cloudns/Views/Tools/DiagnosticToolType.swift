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
            case .dnsPropagation: return "DNS Propagation"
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
            case .cfTrace: return "Edge data center and client IP"
            case .dnsDig: return "DNSSEC check and benchmark"
            case .httpHeader: return "CF-Ray and cache status"
            case .certInspect: return "Chain and expiry countdown"
            case .dnsPropagation: return "6 public resolvers"
            case .edgeLatency: return "Failed probes and jitter"
            case .ipLookup: return "ASN and geolocation"
            case .whois: return "Registrar and expiry"
            case .cfIpRanges: return "Official CIDRs and export"
            case .cidrCalc: return "Masks and host ranges"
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
            case .probing: return "Connectivity"
            case .ipRouting: return "IP & Routing"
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

/// Top of every tool page: the tool icon and one explanation line. The name is the
/// navigation title and the one-line summary already sits on the tool card, so neither
/// is repeated here; the input card starts right away. Same shape on all ten tools.
struct ToolHeaderSection: View {
    let tool: NetworkToolsView.DiagnosticToolType
    let detail: LocalizedStringKey

    var body: some View {
        // Plain header line on the unified card page (no card of its own). The
        // card padding puts the glyph on the same column as the input card's
        // row icons below it, centred against the explanation; the fixed
        // glyph box keeps that centre the same for every tool symbol.
        HStack(alignment: .center, spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: tool.icon, style: .tile)
                .frame(height: DesignTokens.Icon.Spec.tile.columnWidth)
            Text(detail)
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tool shortcuts

/// A row of up to four tools as icon + name (dashboard "Tools", Tools tab "Recently Used").
struct ToolShortcutRow: View {
    let tools: [NetworkToolsView.DiagnosticToolType]

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.grid) {
            ForEach(tools) { tool in
                NavigationLink {
                    TrackedToolDestination(tool: tool)
                } label: {
                    ToolShortcutLabel(icon: tool.icon, title: Text(tool.title))
                }
                .buttonStyle(.plain)
            }
            // Fewer than four recent tools keep the four-column layout of the
            // dashboard row instead of stretching across the card.
            ForEach(tools.count ..< max(4, tools.count), id: \.self) { _ in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, DesignTokens.Spacing.cardPadding)
        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
        .frame(maxWidth: .infinity)
        .adaptiveCardSurface()
    }
}

/// Icon over a short name; the same look wherever a tool is offered as a shortcut.
struct ToolShortcutLabel: View {
    let icon: String
    let title: Text

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            // Fixed glyph box: symbols have different heights, and without it
            // the names under them start on different baselines.
            ListRowIcon(icon: icon, style: .tile)
                .frame(height: DesignTokens.Icon.Spec.tile.columnWidth)
            title
                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                // Reserve two lines so one- and two-line names keep the icons on one baseline.
                .frame(minHeight: DesignTokens.Layout.toolNameTwoLineMinHeight, alignment: .top)
        }
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Touch.minimum, alignment: .top)
        .contentShape(Rectangle())
        .hoverEffect(.lift)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tool page template rows (Tools tab)

/// A dropdown row in a tool's input card, with the same icon column as the query field and
/// toggle rows above/below it, so every input row's label starts on one line.
struct ToolMenuPickerRow<Selection: Hashable>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @Binding var selection: Selection
    let options: [Selection]
    let optionLabel: (Selection) -> Text

    var body: some View {
        DropdownMenuRow(
            title: title, icon: systemImage,
            selection: selection,
            options: options.map { FeatureOption(value: $0, titleText: optionLabel($0)) }
        ) { selection = $0 }
            .unifiedCardRow()
    }
}

/// A verdict row with a meter under it (certificate validity, propagation score): the bar is
/// inset to the text column instead of spanning the card, and its tone matches the icon.
struct ToolMeterRow<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    let systemImage: String
    let tone: StatusTone
    /// Fraction filled, clamped to `0...1`.
    let progress: Double
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            IconListRow(title: title, subtitle: subtitle, systemImage: systemImage, tone: tone) {
                trailing()
            }
            ProgressView(value: min(1, max(0, progress)))
                .tint(tone.fillColor)
                .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                .accessibilityHidden(true)
        }
        .unifiedCardRow()
    }
}

extension ToolMeterRow where Trailing == EmptyView {
    init(title: Text, subtitle: Text? = nil, systemImage: String, tone: StatusTone, progress: Double) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage, tone: tone, progress: progress) {
            EmptyView()
        }
    }
}

/// Monospaced text preview inside a list section (RFC export, allowlist export, body preview,
/// binary mask): wraps and stays selectable, and an empty preview says so instead of showing
/// a blank card that still copies as a success.
struct ToolMonospacedPreviewRow: View {
    let text: String
    let emptyText: LocalizedStringKey

    var body: some View {
        Group {
            if text.isEmpty {
                InlineEmptyRow(emptyText)
            } else {
                Text(verbatim: text)
                    .font(DesignTokens.Typography.caption.monospaced())
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .unifiedCardRow()
    }
}

// MARK: - Tool row box and loading section

extension View {
    /// Row box for tool rows whose content already carries its own height:
    /// a 44 pt touch target (query field, copy button) or `IconListRow`'s
    /// minimum height plus its own vertical padding. `unifiedCardRow()`'s
    /// vertical padding on top of that made those rows 68-76 pt while every
    /// label/value row is `entryRowMinHeight`; the smaller token padding
    /// here brings them back to the same 56 pt, with the same card padding
    /// and minimum height as `unifiedCardRow()`.
    func diagnosticToolRow(verticalPadding: CGFloat = DesignTokens.Spacing.sm) -> some View {
        padding(.horizontal, DesignTokens.Spacing.cardPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.entryRowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// The loading state of a tool page: one untitled card with the shared
/// loading row, at the same minimum height as a result row so the card
/// does not jump when the first result replaces it. (`ToolLoadingRow`
/// already carries its own vertical padding; adding `unifiedCardRow()`
/// on top made the placeholder taller than the rows it stands in for.)
struct DiagnosticToolLoadingSection: View {
    let message: LocalizedStringKey

    var body: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                ToolLoadingRow(message: message)
                    .frame(maxWidth: .infinity, minHeight: DesignTokens.Layout.entryRowMinHeight)
            }
        } footer: {
            EmptyView()
        }
    }
}
