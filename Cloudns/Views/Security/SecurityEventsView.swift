import SwiftUI

// MARK: - SecurityEventsView

struct SecurityEventsView: View {
    let zoneId: String

    @StateObject private var viewModel = SecurityEventsViewModel()
    @State private var searchText = ""

    private var displayedEvents: [SecurityEvent] {
        if searchText.isEmpty { return viewModel.events }
        return viewModel.events.filter {
            $0.clientIP.localizedStandardContains(searchText) ||
                $0.clientCountryName.localizedStandardContains(searchText) ||
                $0.action.localizedStandardContains(searchText) ||
                $0.host.localizedStandardContains(searchText) ||
                $0.source.localizedStandardContains(searchText) ||
                ($0.clientAsn ?? "").localizedStandardContains(searchText)
        }
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchEvents(zoneId: zoneId) }) {
            PlanAwareErrorSection(message: viewModel.events.isEmpty ? nil : viewModel.errorMessage)
            if !displayedEvents.isEmpty {
                UnifiedCardSection(title: Text("Security Events (\(displayedEvents.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(displayedEvents.enumerated()), id: \.element.id) { index, event in
                            SecurityEventCardView(event: event)
                                .unifiedCardRow()
                                .contextMenu {
                                    Button {
                                        copyToClipboard(event.clientIP, toast: "Client IP Copied")
                                    } label: {
                                        Label("Copy IP Address", systemImage: AppSymbol.copy)
                                    }

                                    Button {
                                        copyToClipboard(event.host, toast: "Host Copied")
                                    } label: {
                                        Label("Copy Host URL", systemImage: AppSymbol.copy)
                                    }
                                }
                            if index < displayedEvents.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $searchText,
            prompt: "Search IP, Country or Action"
        )
        .navigationTitle("Security Events")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Security Events…",
            error: viewModel.events.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.events.isEmpty,
            empty: EmptyStateConfig(
                title: "No Security Events",
                systemImage: AppSymbol.verified,
                description: "Your site hasn't blocked any threats recently. Everything is secure!"
            ),
            searchQuery: (viewModel.hasFetchedData && displayedEvents.isEmpty && !searchText.isEmpty) ? searchText : nil,
            onRetry: { Task { await viewModel.fetchEvents(zoneId: zoneId) } }
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchEvents(zoneId: zoneId)
            }
        }
    }
}

// MARK: - SecurityEventCardView

struct SecurityEventCardView: View {
    let event: SecurityEvent

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.iconText) {
            Image(systemName: AppSymbol.securityAlert)
                .font(.system(size: DesignTokens.Icon.Spec.listRow.pointSize, weight: DesignTokens.Icon.Spec.listRow.weight))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(statusTone?.textColor ?? Color.secondary)
                .frame(width: DesignTokens.Icon.Spec.listRow.columnWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.md) {
                    Text(verbatim: "\(countryFlag(countryCode: event.clientCountryName)) \(event.clientIP)")
                        .font(DesignTokens.Typography.body.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DesignTokens.Spacing.md)
                    APIValueLabel.text(event.action)
                        .capsuleBadge(toneForAction(event.action))
                }
                metaText
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: event.host)
                    .font(DesignTokens.Typography.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
        .accessibilityElement(children: .combine)
    }

    /// Date, source and ASN as one meta line instead of two capsules on
    /// their own row.
    private var metaText: Text {
        let base = dateText + Text(verbatim: " · \(event.source.capitalized)")
        guard let asn = event.clientAsn else { return base }
        return base + Text(verbatim: " · AS\(asn)")
    }

    private var dateText: Text {
        if let date = DateFormatters.parseISO8601(event.datetime) {
            return Text(verbatim: date.displayFormatted(date: .abbreviated, time: .shortened))
        }
        return Text(verbatim: event.datetime)
    }

    private var statusTone: StatusTone? {
        switch event.action {
        case "block", "connectionClose": return .error
        case "challenge", "js_challenge", "managed_challenge": return .warning
        default: return nil
        }
    }

    private func toneForAction(_ action: String) -> BadgeTone {
        switch action {
        case "block", "connectionClose": return .error
        case "challenge", "js_challenge", "managed_challenge": return .warning
        case "log": return .accent
        default: return .neutral
        }
    }

    private func countryFlag(countryCode: String) -> String {
        CountryCoordinates.flag(for: countryCode)
    }
}
