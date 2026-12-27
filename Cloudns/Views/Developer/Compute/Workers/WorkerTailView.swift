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
        VStack(spacing: DesignTokens.Spacing.none) {
            filterBar
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.vertical, DesignTokens.Spacing.md)
                .background(DesignTokens.Colors.page)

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
                        description: "No events match the current filter.",
                        actionTitle: "Clear Filter",
                        action: clearFilter
                    )
                } else {
                    NativeSearchEmptyStateView(
                        query: viewModel.searchText,
                        actionTitle: "Clear Filter",
                        action: clearFilter
                    )
                }
            } else {
                List {
                    ForEach(viewModel.filteredEvents) { item in
                        Button {
                            HapticManager.selection()
                            selectedEvent = item
                        } label: {
                            TailEventRowView(item: item)
                        }
                        .accessibilityElement(children: .combine)
                        .listRowInsets(EdgeInsets(top: DesignTokens.Spacing.md, leading: DesignTokens.Spacing.page,
                                                  bottom: DesignTokens.Spacing.md, trailing: DesignTokens.Spacing.page))
                        .listRowBackground(DesignTokens.Colors.page)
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
                .tabBarBottomClearance()
                .scrollContentBackground(.hidden)
            }
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        // On the outer container, not the log list: the search field stays up in the
        // empty states too, where there is no list to carry the dismissal.
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Logs & URLs"
        )
        .navigationTitle("Live Tail Logs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
        .task {
            await viewModel.startStream()
        }
        .onDisappear {
            viewModel.stopStream()
        }
        .sheet(item: $selectedEvent) { event in
            TailEventDetailSheetView(event: event)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
    }

    private func clearFilter() {
        viewModel.searchText = ""
        viewModel.selectedFilter = 0
        HapticManager.selection()
    }

    private var filterBar: some View {
        ViewThatFits(in: .horizontal) {
            filterBarRow
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.grid) {
                statusLabel
                filterPicker
            }
        }
    }

    private var statusLabel: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Circle()
                .fill(viewModel.isStreaming ? StatusTone.success.color : StatusTone.error.color)
                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
            Text(viewModel.isStreaming ? LocalizedStringKey("Connected") : LocalizedStringKey("Paused"))
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                .foregroundStyle(viewModel.isStreaming ? StatusTone.success.textColor : .secondary)
        }
    }

    private var filterPicker: some View {
        Picker("Filter", selection: $viewModel.selectedFilter) {
            Text("All (\(viewModel.events.count))").tag(0)
            Text("Logs").tag(1)
            Text("Exceptions").tag(2)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: DesignTokens.Layout.segmentedMaxWidth)
        .onChange(of: viewModel.selectedFilter) { _ in
            HapticManager.selection()
        }
    }

    private var filterBarRow: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            statusLabel
            Spacer()
            filterPicker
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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack {
                if let method = item.event?.request?.method {
                    Text(verbatim: method).capsuleBadge(.accent)
                } else if item.event?.cron != nil {
                    Text(verbatim: "CRON").capsuleBadge(.accent)
                }

                if let url = item.event?.request?.url {
                    Text(verbatim: url)
                        .font(DesignTokens.Typography.caption.monospaced())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if let outcome = item.outcome {
                    APIValueLabel.text(outcome)
                        .capsuleBadge(outcomeTone)
                }
            }

            if let logs = item.logs, !logs.isEmpty {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    ForEach(logs.prefix(2)) { log in
                        let logText = (log.message ?? []).map(\.displayText).joined(separator: " ")
                        Text(verbatim: logText)
                            .font(DesignTokens.Typography.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if logs.count > 2 {
                        Text("+\(logs.count - 2) more")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let timestamp = item.eventTimestamp {
                Text(verbatim: Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000)
                    .displayFormatted(date: .omitted, time: .standard))
                    .font(DesignTokens.Typography.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if let exceptions = item.exceptions, !exceptions.isEmpty {
                ForEach(exceptions) { ex in
                    Text(verbatim: ex.message ?? String(localized: "Unhandled Exception"))
                        .font(DesignTokens.Typography.caption.monospaced())
                        .foregroundStyle(StatusTone.error.textColor)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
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
            return []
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
        event.eventTimestamp != nil
            || event.event?.request?.method != nil
            || (scriptName == nil && (event.event?.request?.url != nil || event.event?.cron != nil))
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                ResourceHeaderCard(
                    systemImage: AppSymbol.workers,
                    title: headerTitle,
                    subtitle: headerSubtitle,
                    badges: headerBadges
                )

                if hasOverviewRows {
                    UnifiedCardSection(title: "Event Overview") {
                        UnifiedCardGroup {
                            if let timestamp = event.eventTimestamp {
                                LabeledValueRow(
                                    title: "Time",
                                    value: Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000)
                                        .displayFormatted(date: .abbreviated, time: .standard)
                                )
                            }
                            if let method = event.event?.request?.method {
                                if event.eventTimestamp != nil { UnifiedCardDivider() }
                                LabeledValueRow(title: "HTTP Method", value: method, isTechnical: true)
                            }
                            // URL/cron are the header subtitle; only repeat the
                            // full URL when there was no script name to headline.
                            if scriptName == nil, let url = event.event?.request?.url {
                                if event.eventTimestamp != nil || event.event?.request?.method != nil {
                                    UnifiedCardDivider()
                                }
                                LabeledValueRow(title: "URL", value: url, isTechnical: true)
                            }
                            if scriptName == nil, let cron = event.event?.cron {
                                if event.eventTimestamp != nil || event.event?.request?.method != nil {
                                    UnifiedCardDivider()
                                }
                                LabeledValueRow(title: "Cron Schedule", value: cron, isTechnical: true)
                            }
                        }
                    }
                }

                if let logs = event.logs, !logs.isEmpty {
                    UnifiedCardSection(title: Text("Console Logs (\(logs.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(logs.enumerated()), id: \.element.id) { index, log in
                                let levelText = log.level?.uppercased() ?? "LOG"
                                let isErr = log.level == "error"
                                let logText = (log.message ?? []).map(\.displayText).joined(separator: " ")

                                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.grid) {
                                    Text(verbatim: levelText)
                                        .capsuleBadge(isErr ? .error : .accent)
                                    Text(verbatim: logText)
                                        .font(DesignTokens.Typography.caption.monospaced())
                                        .displayValue()
                                }
                                .unifiedCardRow()
                                if index < logs.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }

                if let exceptions = event.exceptions, !exceptions.isEmpty {
                    UnifiedCardSection(title: Text("Exceptions (\(exceptions.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(exceptions.enumerated()), id: \.element.id) { index, ex in
                                VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
                                    Text(ex.name ?? String(localized: "Exception"))
                                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                                        .foregroundStyle(StatusTone.error.textColor)
                                    if let msg = ex.message, !msg.isEmpty {
                                        Text(verbatim: msg)
                                            .font(DesignTokens.Typography.caption.monospaced())
                                            .displayValue()
                                    }
                                }
                                .unifiedCardRow()
                                if index < exceptions.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }
            }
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
