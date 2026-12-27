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

    private var auditSearchQuery: String? {
        let searching = !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (viewModel.hasFetchedData && viewModel.filteredLogs.isEmpty && searching) ? viewModel.searchText : nil
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchLogs() }) {
            if !viewModel.filteredLogs.isEmpty {
                UnifiedCardSection(content: {
                    UnifiedCardRows(items: viewModel.filteredLogs) { log in
                        Button {
                            selectedLog = log
                            HapticManager.selection()
                        } label: {
                            AuditLogRowView(log: log)
                                .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                    }
                }, footer: {
                    // The service fetches at most 5 pages of 100; a full 500 means
                    // older events exist beyond what search can see.
                    if viewModel.logs.count >= 500 {
                        FeatureFooter(text: "Showing the most recent 500 events.")
                    }
                })
            }
        }
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Logs"
        )
        .navigationTitle("Audit Logs")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedLog) { log in
            NavigationStack {
                AuditLogDetailSheetView(log: log)
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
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
            searchQuery: auditSearchQuery,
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

    /// Icon column at the current Dynamic Type size (capped like `UnifiedCardDivider`),
    /// so the summary indent keeps meeting the title text at large sizes.
    @ScaledMetric(relativeTo: .body) private var scaledColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var indent: CGFloat {
        min(max(scaledColumn, DesignTokens.Icon.Spec.listRow.columnWidth), DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
            + DesignTokens.Spacing.iconText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
            // Result badge and chevron on the trailing edge, one aligned column.
            // Resource type is in the summary and detail header; a second badge
            // squeezed the title at large text sizes.
            SettingsTrailingRow(
                title: Text(LocalizedStringKey(log.displayActionKey)),
                systemImage: log.actionIcon,
                showsChevron: true
            ) {
                if let result = log.action?.result {
                    Text(result ? LocalizedStringKey("Success") : LocalizedStringKey("Failed"))
                        .capsuleBadge(result ? .success : .error)
                }
            }

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                log.primarySummaryView
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let context = contextText {
                    context
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, indent)
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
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
        UnifiedCardPage {
            // The header is its own card on the unified page, no group around it.
            ResourceHeaderCard(
                systemImage: log.actionIcon,
                title: headerTitle,
                badges: headerBadges
            )

            UnifiedCardSection(title: "Operation Summary") {
                UnifiedCardGroup {
                    log.primarySummaryView
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(.primary)
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    // Empty shows the shared "Not Set", not a hand-written dash.
                    LabeledValueRow(title: "Action Type", value: log.action?.type ?? "", isTechnical: true)
                    if let info = log.action?.info, !info.isEmpty {
                        UnifiedCardDivider()
                        LabeledValueRow(title: "Action Info", value: info)
                    }
                    if let iface = log.interface, !iface.isEmpty {
                        UnifiedCardDivider()
                        LabeledValueRow(title: "Interface", value: iface, isTechnical: true)
                    }
                    if let when = log.when, let date = DateFormatters.parseISO8601(when) {
                        UnifiedCardDivider()
                        LabeledValueRow(
                            title: "Time",
                            value: date.displayFormatted(date: .abbreviated, time: .shortened)
                        )
                    }
                    UnifiedCardDivider()
                    // The identifier closes the summary group instead of sitting alone in an
                    // unlabeled card at the bottom of the sheet.
                    LabeledValueRow(title: "Audit Log ID", value: log.id, isTechnical: true)
                }
            }

            if hasChanges {
                UnifiedCardSection(title: "Changes & Payload") {
                    UnifiedCardGroup {
                        if let oldText = formattedOldValue, !oldText.isEmpty {
                            changeValueRow(
                                title: "Previous Value (Before)",
                                systemImage: AppSymbol.remove,
                                tone: .error,
                                text: oldText
                            )
                            .unifiedCardRow()
                        }
                        if let newText = formattedNewValue, !newText.isEmpty {
                            if let oldText = formattedOldValue, !oldText.isEmpty {
                                UnifiedCardDivider()
                            }
                            changeValueRow(
                                title: "New Value (After)",
                                systemImage: AppSymbol.insert,
                                tone: .success,
                                text: newText
                            )
                            .unifiedCardRow()
                        }
                    }
                }
            }

            if let meta = log.metadata, !meta.isEmpty {
                UnifiedCardSection(title: "Metadata & Context") {
                    UnifiedCardGroup {
                        ForEach(Array(meta.keys.sorted().enumerated()), id: \.element) { index, key in
                            if let val = meta[key] {
                                if index > 0 {
                                    UnifiedCardDivider()
                                }
                                // Metadata keys are API field names, shown verbatim — never run
                                // through localization, where a key could collide with UI copy.
                                LabeledContent {
                                    Text(verbatim: val.description)
                                        .font(DesignTokens.Typography.callout.monospaced())
                                        .displayValue()
                                        .multilineTextAlignment(.trailing)
                                        .textSelection(.enabled)
                                } label: {
                                    Text(verbatim: key)
                                }
                                .unifiedCardRow()
                            }
                        }
                    }
                }
            }

            if hasActorDetails {
                UnifiedCardSection(title: "Actor Details") {
                    UnifiedCardGroup {
                        if let email = log.actor?.email, !email.isEmpty {
                            LabeledValueRow(title: "Actor Email", value: email, isTechnical: true)
                        }
                        if let actorType = log.actor?.type, !actorType.isEmpty {
                            if !(log.actor?.email ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Actor Type", value: actorType, isTechnical: true)
                        }
                        if let actorId = log.actor?.id, !actorId.isEmpty {
                            if !(log.actor?.email ?? "").isEmpty || !(log.actor?.type ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Actor ID", value: actorId, isTechnical: true)
                        }
                        if let ip = log.actor?.ip, !ip.isEmpty {
                            if !(log.actor?.email ?? "").isEmpty || !(log.actor?.type ?? "").isEmpty
                                || !(log.actor?.id ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Source IP", value: ip, isTechnical: true)
                        }
                    }
                }
            }

            if hasTargetResource {
                UnifiedCardSection(title: "Target Resource") {
                    UnifiedCardGroup {
                        if let resType = log.resource?.type, !resType.isEmpty {
                            LabeledValueRow(title: "Resource Type", value: resType, isTechnical: true)
                        }
                        if let resId = log.resource?.id, !resId.isEmpty {
                            if !(log.resource?.type ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Resource ID", value: resId, isTechnical: true)
                        }
                        if let zoneName = log.zone?.name, !zoneName.isEmpty {
                            if !(log.resource?.type ?? "").isEmpty || !(log.resource?.id ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Zone", value: zoneName, isTechnical: true)
                        }
                        if let zoneId = log.zone?.id, !zoneId.isEmpty {
                            if !(log.resource?.type ?? "").isEmpty || !(log.resource?.id ?? "").isEmpty
                                || !(log.zone?.name ?? "").isEmpty {
                                UnifiedCardDivider()
                            }
                            LabeledValueRow(title: "Zone ID", value: zoneId, isTechnical: true)
                        }
                    }
                }
            }
        }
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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.textStack) {
            Label(title, systemImage: systemImage)
                .symbolRenderingMode(.monochrome)
                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(tone.textColor)
            RuleExpressionText(expression: text)
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
    }

    private var hasChanges: Bool {
        [formattedOldValue, formattedNewValue].contains { !($0 ?? "").isEmpty }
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
