import SwiftUI

// MARK: - WorkerTailView

// Apple HIG Compliant Cloudflare Worker WebSocket Live Tail Log Streamer

struct WorkerTailView: View {
    let accountId: String
    let scriptName: String

    @StateObject private var viewModel: WorkerTailViewModel
    @State private var selectedEvent: TailTraceItem?

    init(accountId: String, scriptName: String) {
        self.accountId = accountId
        self.scriptName = scriptName
        _viewModel = StateObject(wrappedValue: WorkerTailViewModel(accountId: accountId, scriptName: scriptName))
    }

    var body: some View {
        VStack(spacing: 0) {
            filterBar
                .padding(.horizontal, LayoutSpacing.page)
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground))

            Divider()

            if viewModel.events.isEmpty {
                emptyState
            } else if viewModel.filteredEvents.isEmpty {
                // Events exist but the filter/search excludes them all; a blank
                // list here looked like the stream had died.
                if viewModel.searchText.isEmpty {
                    NativeEmptyStateView(
                        title: "No Matching Events",
                        systemImage: AppSymbol.filter,
                        description: "No events match the current filter."
                    )
                } else {
                    NativeSearchEmptyStateView(query: viewModel.searchText)
                }
            } else {
                ScrollViewReader { _ in
                    List {
                        ForEach(viewModel.filteredEvents) { item in
                            Button {
                                HapticManager.selection()
                                selectedEvent = item
                            } label: {
                                TailEventRowView(item: item)
                            }
                            .listRowInsets(EdgeInsets(top: 8, leading: LayoutSpacing.page, bottom: 8, trailing: LayoutSpacing.page))
                            .listRowBackground(Color(uiColor: .systemBackground))
                            .contextMenu {
                                if let url = item.event?.request?.url {
                                    Button {
                                        copyToClipboard(url, toast: "URL Copied")
                                    } label: {
                                        Label("Copy Request URL", systemImage: AppSymbol.copy)
                                    }
                                }
                                if let outcome = item.outcome {
                                    Button {
                                        copyToClipboard(outcome, toast: "Outcome Copied")
                                    } label: {
                                        Label("Copy Outcome", systemImage: AppSymbol.copy)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        // On the outer container, not the log list: the search field stays up in the
        // empty states too, where there is no list to carry the dismissal.
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Logs & URLs"
        )
        .navigationTitle("Live Tail Logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 8) {
                    Button {
                        HapticManager.impact(.light)
                        viewModel.clearLogs()
                    } label: {
                        Image(systemName: AppSymbol.delete)
                    }
                    .accessibilityLabel("Clear Logs")
                    .disabled(viewModel.events.isEmpty)

                    Button {
                        HapticManager.impact(.light)
                        if viewModel.isStreaming {
                            viewModel.stopStream()
                        } else {
                            Task { await viewModel.startStream() }
                        }
                    } label: {
                        // Toolbar control: theme color like the other toolbar buttons; status is shown in the filter bar.
                        Image(systemName: viewModel.isStreaming ? AppSymbol.pause : AppSymbol.resume)
                    }
                    .accessibilityLabel(viewModel.isStreaming ? Text("Pause Stream") : Text("Resume Stream"))
                }
            }
        }
        .task {
            await viewModel.startStream()
        }
        .onDisappear {
            viewModel.stopStream()
        }
        .sheet(item: $selectedEvent) { event in
            TailEventDetailSheetView(event: event)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(viewModel.isStreaming ? StatusTone.success.color : StatusTone.error.color)
                    .frame(width: 8, height: 8)
                Text(viewModel.isStreaming ? LocalizedStringKey("Connected") : LocalizedStringKey("Paused"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(viewModel.isStreaming ? StatusTone.success.textColor : .secondary)
            }

            Spacer()

            Picker("Filter", selection: $viewModel.selectedFilter) {
                Text("All (\(viewModel.events.count))").tag(0)
                Text("Logs").tag(1)
                Text("Exceptions").tag(2)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            .onChange(of: viewModel.selectedFilter) { _ in
                HapticManager.selection()
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if let errorMessage = viewModel.errorMessage, !viewModel.isStreaming {
            NativeErrorStateView(message: LocalizedStringKey(errorMessage)) {
                Task { await viewModel.startStream() }
            }
        } else if viewModel.isStreaming {
            NativeLoadingStateView(message: "Listening for live Worker events…")
        } else {
            NativeEmptyStateView(
                title: "Log Stream Paused",
                systemImage: AppSymbol.pause,
                description: "Stream is paused. Tap Resume to start listening for live edge execution events.",
                actionTitle: "Resume Stream"
            ) {
                Task { await viewModel.startStream() }
            }
        }
    }
}

// MARK: - TailEventRowView (Inlined & Cohesive)

struct TailEventRowView: View {
    let item: TailTraceItem

    private var outcomeTone: BadgeTone {
        switch item.outcome?.lowercased() {
        case "ok": return .success
        case "exception": return .error
        case "canceled": return .warning
        default: return .neutral
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let method = item.event?.request?.method {
                    Text(verbatim: method).capsuleBadge(.accent)
                } else if item.event?.cron != nil {
                    Text(verbatim: "CRON").capsuleBadge(.accent)
                }

                if let url = item.event?.request?.url {
                    Text(url)
                        .font(.caption.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Spacer()

                if let outcome = item.outcome {
                    APIValueLabel.text(outcome)
                        .capsuleBadge(outcomeTone)
                }
            }

            if let logs = item.logs, !logs.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(logs.prefix(2)) { log in
                        let logText = (log.message ?? []).map(\.displayText).joined(separator: " ")
                        Text(logText)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            if let exceptions = item.exceptions, !exceptions.isEmpty {
                ForEach(exceptions) { ex in
                    Text(ex.message ?? String(localized: "Unhandled Exception"))
                        .font(.caption.monospaced())
                        .foregroundStyle(StatusTone.error.textColor)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - TailEventDetailSheetView (Inlined & Cohesive)

struct TailEventDetailSheetView: View {
    let event: TailTraceItem
    @Environment(\.dismiss) private var dismiss

    private var scriptName: String? {
        event.scriptName.flatMap { $0.isEmpty ? nil : $0 }
    }

    private var headerTitle: String {
        scriptName ?? event.event?.request?.url ?? event.event?.cron
            ?? String(localized: "Event Details")
    }

    private var headerSubtitle: String? {
        guard scriptName != nil else { return nil }
        return event.event?.request?.url ?? event.event?.cron
    }

    private var headerBadges: [HeaderBadge] {
        guard let outcome = event.outcome, !outcome.isEmpty else {
            return [HeaderBadge("Unknown", style: .neutral)]
        }
        let tone: StatusTone
        switch outcome.lowercased() {
        case "ok": tone = .success
        case "exception": tone = .error
        case "canceled": tone = .warning
        default: tone = .inactive
        }
        return [HeaderBadge(verbatim: APIValueLabel.string(outcome), style: .status(tone))]
    }

    private var hasOverviewRows: Bool {
        event.event?.request?.method != nil
            || event.event?.request?.url != nil
            || event.event?.cron != nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ResourceHeaderCard(
                        systemImage: AppSymbol.workers,
                        title: headerTitle,
                        subtitle: headerSubtitle,
                        badges: headerBadges
                    )
                    .cardListRow()
                }

                if hasOverviewRows {
                    Section(header: Text("Event Overview")) {
                        if let method = event.event?.request?.method {
                            LabeledValueRow(title: "HTTP Method", value: method, isTechnical: true)
                        }
                        if let url = event.event?.request?.url {
                            LabeledValueRow(title: "URL", value: url, isTechnical: true)
                        }
                        if let cron = event.event?.cron {
                            LabeledValueRow(title: "Cron Schedule", value: cron, isTechnical: true)
                        }
                    }
                }

                if let logs = event.logs, !logs.isEmpty {
                    Section(header: Text("Console Logs (\(logs.count))")) {
                        ForEach(logs) { log in
                            let levelText = log.level?.uppercased() ?? "LOG"
                            let isErr = log.level == "error"
                            let logText = (log.message ?? []).map(\.displayText).joined(separator: " ")

                            HStack(alignment: .firstTextBaseline, spacing: LayoutSpacing.grid) {
                                Text(verbatim: levelText)
                                    .capsuleBadge(isErr ? .error : .accent)
                                Text(verbatim: logText)
                                    .font(.caption.monospaced())
                                    .displayValue()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if let exceptions = event.exceptions, !exceptions.isEmpty {
                    Section(header: Text("Exceptions (\(exceptions.count))")) {
                        ForEach(exceptions) { ex in
                            VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
                                Text(ex.name ?? String(localized: "Exception"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(StatusTone.error.textColor)
                                if let msg = ex.message, !msg.isEmpty {
                                    Text(verbatim: msg)
                                        .font(.caption.monospaced())
                                        .displayValue()
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Event Details")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
