import SwiftUI

// MARK: - SecurityEventsView

// Apple HIG Compliant Cloudflare Security Events Log & Threat Activity Timeline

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
                ($0.clientAsn ?? "").localizedStandardContains(searchText)
        }
    }

    var body: some View {
        List {
            if !displayedEvents.isEmpty {
                Section(header: Text("Security Events (\(displayedEvents.count))")) {
                    ForEach(displayedEvents) { event in
                        SecurityEventCardView(event: event)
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
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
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
        .refreshable {
            await viewModel.fetchEvents(zoneId: zoneId)
        }
    }
}

// MARK: - SecurityEventCardView (Inlined & Cohesive)

struct SecurityEventCardView: View {
    let event: SecurityEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            IconListRow(
                title: Text(verbatim: "\(countryFlag(countryCode: event.clientCountryName)) \(event.clientIP)"),
                subtitle: dateText,
                systemImage: AppSymbol.securityAlert,
                tone: statusTone
            ) {
                APIValueLabel.text(event.action)
                    .capsuleBadge(toneForAction(event.action))
            }

            HStack(spacing: 8) {
                Text("Source / Engine")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(verbatim: event.source.capitalized)
                    .font(.footnote)
                Spacer(minLength: 8)
                if let asn = event.clientAsn {
                    Text("ASN")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(verbatim: "AS\(asn)")
                        .font(.footnote.monospacedDigit())
                }
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)

            VStack(alignment: .leading, spacing: 2) {
                Text("Target URL")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(verbatim: event.host)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(2)
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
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
