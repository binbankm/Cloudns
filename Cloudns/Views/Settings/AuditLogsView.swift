import SwiftUI

// MARK: - AuditLogsView

struct AuditLogsView: View {
    let accountId: String
    @StateObject private var viewModel: AuditLogsViewModel
    @State private var selectedLog: AuditLog?

    init(accountId: String = "") {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: AuditLogsViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            if !viewModel.filteredLogs.isEmpty {
                Section {
                    ForEach(viewModel.filteredLogs) { log in
                        Button {
                            selectedLog = log
                            HapticManager.selection()
                        } label: {
                            AuditLogRowView(log: log)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Logs"
        )
        .navigationTitle("Audit Logs")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.fetchLogs()
        }
        .sheet(item: $selectedLog) { log in
            NavigationStack {
                AuditLogDetailSheetView(log: log)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Audit Logs…",
            error: viewModel.logs.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.logs.isEmpty,
            empty: EmptyStateConfig(
                title: "No Audit Logs",
                systemImage: AppSymbol.clipboard,
                description: "No recent account audit logs or modification records found."
            ),
            searchQuery: (viewModel.hasFetchedData && viewModel.filteredLogs.isEmpty && !viewModel.searchText.isEmpty) ? viewModel.searchText : nil,
            onRetry: { Task { await viewModel.fetchLogs() } }
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchLogs()
            }
        }
    }
}

// MARK: - AuditLogRowView

/// One audit event in the standard list shape: action with resource/result badges, the
/// one-line summary, then actor and time in the caption style every other row uses.
/// The full context (IP, resource id, payload) lives in the detail sheet, so the row
/// stays scannable instead of stacking four differently-sized lines.
struct AuditLogRowView: View {
    let log: AuditLog

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
            HStack {
                IconListRow(
                    title: Text(LocalizedStringKey(log.displayActionKey)),
                    systemImage: log.actionIcon
                ) {
                    Text(LocalizedStringKey(log.friendlyResourceTypeKey))
                        .capsuleBadge(.neutral)

                    if let result = log.action?.result {
                        Text(result ? LocalizedStringKey("Success") : LocalizedStringKey("Failed"))
                            .capsuleBadge(result ? .success : .error)
                    }
                }
                RowChevron()
            }

            VStack(alignment: .leading, spacing: 2) {
                log.primarySummaryView
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let context = contextText {
                    context
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "actor@example.com • 12 Dec 2026, 10:30" — whichever parts the event carries.
    private var contextText: Text? {
        var parts: [String] = []
        if let email = log.actor?.email, !email.isEmpty {
            parts.append(email)
        } else if let actorType = log.actor?.type, !actorType.isEmpty {
            parts.append(actorType.uppercased())
        }
        if let when = log.when, let date = DateFormatters.parseISO8601(when) {
            parts.append(date.displayFormatted(date: .abbreviated, time: .shortened))
        }
        guard !parts.isEmpty else { return nil }
        return Text(verbatim: parts.joined(separator: " • "))
    }
}

// MARK: - AuditLogDetailSheetView

struct AuditLogDetailSheetView: View {
    let log: AuditLog
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: log.actionIcon,
                    title: headerTitle,
                    badges: headerBadges
                )
                .cardListRow()
            }

            Section("Operation Summary") {
                log.primarySummaryView
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                // Empty shows the shared "Not Set", not a hand-written dash.
                LabeledValueRow(title: "Action Type", value: log.action?.type ?? "", isTechnical: true)
                if let info = log.action?.info, !info.isEmpty {
                    LabeledValueRow(title: "Action Info", value: info)
                }
                if let iface = log.interface, !iface.isEmpty {
                    LabeledValueRow(title: "Interface", value: iface, isTechnical: true)
                }
                if let when = log.when {
                    if let date = DateFormatters.parseISO8601(when) {
                        LabeledValueRow(
                            title: "Time (Local)",
                            value: date.displayFormatted(date: .abbreviated, time: .shortened)
                        )
                    }
                    LabeledValueRow(title: "Time (UTC)", value: when, isTechnical: true)
                }
                // The identifier closes the summary group instead of sitting alone in an
                // unlabeled card at the bottom of the sheet.
                LabeledValueRow(title: "Audit Log ID", value: log.id, isTechnical: true)
            }

            if hasChanges {
                Section("Changes & Payload") {
                    if let oldText = formattedOldValue, !oldText.isEmpty {
                        changeValueRow(
                            title: "Previous Value (Before)",
                            systemImage: AppSymbol.remove,
                            tone: .error,
                            text: oldText
                        )
                    }
                    if let newText = formattedNewValue, !newText.isEmpty {
                        changeValueRow(
                            title: "New Value (After)",
                            systemImage: AppSymbol.insert,
                            tone: .success,
                            text: newText
                        )
                    }
                }
            }

            if let meta = log.metadata, !meta.isEmpty {
                Section("Metadata & Context") {
                    ForEach(Array(meta.keys.sorted()), id: \.self) { key in
                        if let val = meta[key] {
                            // Metadata keys are API field names, shown verbatim — never run
                            // through localization, where a key could collide with UI copy.
                            LabeledContent {
                                Text(verbatim: val.description)
                                    .font(.callout.monospaced())
                                    .displayValue()
                                    .multilineTextAlignment(.trailing)
                                    .textSelection(.enabled)
                            } label: {
                                Text(verbatim: key)
                            }
                        }
                    }
                }
            }

            if hasActorDetails {
                Section("Actor Details") {
                    if let email = log.actor?.email, !email.isEmpty {
                        LabeledValueRow(title: "Actor Email", value: email, isTechnical: true)
                    }
                    if let actorType = log.actor?.type, !actorType.isEmpty {
                        LabeledValueRow(title: "Actor Type", value: actorType, isTechnical: true)
                    }
                    if let actorId = log.actor?.id, !actorId.isEmpty {
                        LabeledValueRow(title: "Actor ID", value: actorId, isTechnical: true)
                    }
                    if let ip = log.actor?.ip, !ip.isEmpty {
                        LabeledValueRow(title: "Source IP", value: ip, isTechnical: true)
                    }
                }
            }

            if hasTargetResource {
                Section("Target Resource") {
                    if let resType = log.resource?.type, !resType.isEmpty {
                        LabeledValueRow(title: "Resource Type", value: resType, isTechnical: true)
                    }
                    if let resId = log.resource?.id, !resId.isEmpty {
                        LabeledValueRow(title: "Resource ID", value: resId, isTechnical: true)
                    }
                    if let zoneName = log.zone?.name, !zoneName.isEmpty {
                        LabeledValueRow(title: "Zone", value: zoneName, isTechnical: true)
                    }
                    if let zoneId = log.zone?.id, !zoneId.isEmpty {
                        LabeledValueRow(title: "Zone ID", value: zoneId, isTechnical: true)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Audit Log Detail")
        .navigationBarTitleDisplayMode(.inline)
        .presentationDragIndicator(.visible)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    dismiss()
                }
            }
        }
    }

    private var headerTitle: String {
        let action = String(localized: String.LocalizationValue(log.displayActionKey))
        let resource = String(localized: String.LocalizationValue(log.friendlyResourceTypeKey))
        return "\(action) • \(resource)"
    }

    /// One before/after payload: tone label over the shared monospaced expression box.
    private func changeValueRow(
        title: LocalizedStringKey,
        systemImage: String,
        tone: StatusTone,
        text: String
    ) -> some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.textStack) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tone.textColor)
            RuleExpressionText(expression: text)
        }
        .padding(.vertical, 2)
    }

    private var hasChanges: Bool {
        return formattedOldValue != nil || formattedNewValue != nil
    }

    private var formattedOldValue: String? {
        if let json = log.oldValueJson, !json.isEmpty {
            let val = AnyJSONValue.dictionary(json)
            return val.prettyJSONString
        }
        if let old = log.oldValue, old != .null && old != .string("") {
            return old.prettyJSONString
        }
        return nil
    }

    private var formattedNewValue: String? {
        if let json = log.newValueJson, !json.isEmpty {
            let val = AnyJSONValue.dictionary(json)
            return val.prettyJSONString
        }
        if let new = log.newValue, new != .null && new != .string("") {
            return new.prettyJSONString
        }
        return nil
    }

    private var headerBadges: [HeaderBadge] {
        guard let result = log.action?.result else { return [] }
        return [
            result
                ? HeaderBadge("Success", style: .status(.success))
                : HeaderBadge("Failed", style: .status(.error))
        ]
    }

    private var hasActorDetails: Bool {
        [log.actor?.email, log.actor?.type, log.actor?.id, log.actor?.ip]
            .contains { !($0 ?? "").isEmpty }
    }

    private var hasTargetResource: Bool {
        [log.resource?.type, log.resource?.id, log.zone?.name, log.zone?.id]
            .contains { !($0 ?? "").isEmpty }
    }
}
