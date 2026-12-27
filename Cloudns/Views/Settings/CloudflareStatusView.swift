import SwiftUI

// MARK: - CloudflareStatusView

struct CloudflareStatusView: View {
    @StateObject private var viewModel = CloudflareStatusViewModel()
    @State private var selectedTab: StatusFilterTab = .issues
    @State private var searchText: String = ""

    enum StatusFilterTab: Int, CaseIterable, Identifiable {
        case issues = 0
        case services = 1
        case pops = 2

        var id: Int { rawValue }
    }

    private var allComponents: [CFComponentItem] {
        // Group headers mirror their children; listing them double-counts issues
        // and shows a header row as if it were a service.
        (viewModel.summary?.components ?? []).filter { $0.group != true }
    }

    private var issuesComponents: [CFComponentItem] {
        allComponents.filter { $0.status.lowercased() != "operational" }
    }

    private var servicesComponents: [CFComponentItem] {
        allComponents.filter { isCoreService($0.name) }
    }

    private var popsComponents: [CFComponentItem] {
        allComponents.filter { isDataCenter($0.name) }
    }

    private func filteredIncidents(_ incidents: [CFIncidentItem]?) -> [CFIncidentItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return incidents ?? [] }
        return (incidents ?? []).filter { $0.name.lowercased().contains(query) }
    }

    private var displayedComponents: [CFComponentItem] {
        let baseList: [CFComponentItem]
        switch selectedTab {
        case .issues:
            baseList = issuesComponents
        case .services:
            baseList = servicesComponents
        case .pops:
            baseList = popsComponents
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            return baseList
        }

        return baseList.filter {
            $0.name.lowercased().contains(query) ||
                (extractIATA($0.name)?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // Segmented Picker Header
            Picker("Category", selection: $selectedTab) {
                Text(viewModel.hasFetchedData ? "Issues (\(issuesComponents.count))" : "Issues").tag(StatusFilterTab.issues)
                Text(viewModel.hasFetchedData ? "Services (\(servicesComponents.count))" : "Services").tag(StatusFilterTab.services)
                Text(viewModel.hasFetchedData ? "PoPs (\(popsComponents.count))" : "PoPs").tag(StatusFilterTab.pops)
            }
            .pickerStyle(SegmentedPickerStyle())
            .frame(maxWidth: DesignTokens.Layout.pickerClusterWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.vertical, DesignTokens.Spacing.md)
            .background(DesignTokens.Colors.page)
            .onChange(of: selectedTab) { _ in
                HapticManager.selection()
                searchText = ""
            }

            contentView
        }
        .expandableSearch(
            text: $searchText,
            prompt: "Search Services or PoPs"
        )
        .keyboardDismissible()
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .navigationTitle("System Status")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let url = URL(string: "https://www.cloudflarestatus.com") {
                    Link(destination: url) {
                        Image(systemName: AppSymbol.openInSafari)
                            .symbolRenderingMode(.monochrome)
                            .accessibilityLabel("Open Statuspage in Browser")
                    }
                }
            }
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchStatus()
                // Default to services tab if 0 active issues
                if let summary = viewModel.summary {
                    let issueCount = allComponents.filter { $0.status.lowercased() != "operational" }.count
                    if issueCount == 0 && (summary.incidents?.isEmpty ?? true)
                        && (summary.scheduledMaintenances?.isEmpty ?? true) {
                        selectedTab = .services
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchStatus() }) {
            if let summary = viewModel.summary {
                // MARK: - Overall Banner

                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    UnifiedCardSection {
                        UnifiedCardGroup {
                            overallStatusRow(summary: summary)
                        }
                    } footer: {
                        EmptyView()
                    }
                }

                // MARK: - Active Incidents (if any)

                let incidents = filteredIncidents(summary.incidents)
                if !incidents.isEmpty {
                    UnifiedCardSection(title: Text("Official Incidents (\(incidents.count))")) {
                        UnifiedCardRows(items: incidents) { inc in
                            incidentRow(inc)
                        }
                    }
                }

                let maintenances = filteredIncidents(summary.scheduledMaintenances)
                if !maintenances.isEmpty {
                    UnifiedCardSection(title: Text("Scheduled Maintenance (\(maintenances.count))")) {
                        UnifiedCardRows(items: maintenances) { maintenance in
                            incidentRow(maintenance)
                        }
                    }
                }

                // MARK: - Displayed Component List

                if !displayedComponents.isEmpty {
                    // The segment already shows the total; the header count
                    // only adds information while searching filters the list.
                    UnifiedCardSection(
                        title: Text(
                            searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? sectionHeaderTitle(tab: selectedTab)
                                : sectionHeaderTitle(tab: selectedTab, count: displayedComponents.count)
                        )
                    ) {
                        UnifiedCardRows(items: displayedComponents) { comp in
                            componentRow(comp)
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading System Status…",
            error: (viewModel.summary == nil) ? viewModel.errorMessage : nil,
            // Not while incidents are on screen: the overlay would cover them.
            isEmpty: viewModel.hasFetchedData && viewModel.summary == nil
                && displayedComponents.isEmpty && searchText.isEmpty,
            empty: emptyConfig,
            searchQuery: (viewModel.hasFetchedData && displayedComponents.isEmpty && !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && filteredIncidents(viewModel.summary?.incidents).isEmpty
                && filteredIncidents(viewModel.summary?.scheduledMaintenances).isEmpty) ? searchText : nil,
            onRetry: {
                Task { await viewModel.fetchStatus() }
            }
        )
    }

    /// The issues tab gets the all-clear state; an empty services/PoPs list (a summary
    /// that carried no components) is a plain not-found, not a claim that all is well.
    private var emptyConfig: EmptyStateConfig {
        if selectedTab == .issues, viewModel.summary?.status?.indicator == "none" {
            return EmptyStateConfig(
                title: "All Systems Operational",
                systemImage: AppSymbol.success
            )
        }
        return EmptyStateConfig(title: "Not Found", systemImage: AppSymbol.systemStatus)
    }

    // MARK: - Component Row View

    private func componentRow(_ comp: CFComponentItem) -> some View {
        let tone = statusTone(comp.status)
        // No subtitle: a PoP name already carries its airport code ("… - (SJC)").
        return SettingsTrailingRow(
            title: Text(verbatim: comp.name),
            systemImage: comp.status.lowercased() == "under_maintenance" ? AppSymbol.clock : tone.symbol,
            tone: tone
        ) {
            statusBadge(comp.status)
        }
        .unifiedCardRow()
    }

    // MARK: - Incident Row View

    private func incidentRow(_ inc: CFIncidentItem) -> some View {
        // Icon and badge share one tone, so a resolved incident is not drawn as a warning.
        SettingsTrailingRow(
            title: Text(verbatim: inc.name),
            subtitle: incidentUpdatedText(inc),
            systemImage: AppSymbol.cloudflareIncident,
            tone: incidentStatusTone(inc.status)
        ) {
            Text(incidentStatusKey(inc.status))
                .capsuleBadge(incidentTone(inc.status))
        }
        .unifiedCardRow()
    }

    private func incidentUpdatedText(_ inc: CFIncidentItem) -> Text? {
        guard let updated = inc.updatedAt, let date = DateFormatters.parseISO8601(updated) else { return nil }
        return Text("Updated: \(date.displayFormatted(date: .abbreviated, time: .shortened))")
    }

    // MARK: - Overall status row

    /// The overall state as one standard status row (tone icon, title, one gray line) instead of a
    /// solid banner card, so it matches every other status row in the app.
    private func overallStatusRow(summary: CFStatusSummary) -> some View {
        let isOperational = summary.status?.indicator == "none"
        // Statuspage indicators: none / minor / major / critical / maintenance.
        let tone: StatusTone
        switch summary.status?.indicator {
        case "none": tone = .success
        case "major", "critical": tone = .error
        case "maintenance": tone = .inactive
        default: tone = .warning
        }
        // Statuspage sends English text; the "all clear" case is shown in the app language.
        let title = isOperational
            ? Text("All Systems Operational")
            : Text(verbatim: summary.status?.description ?? String(localized: "Status Unknown"))
        // All-clear needs no subtitle repeating it; a problem state explains itself.
        let subtitle: LocalizedStringKey? = isOperational
            ? nil
            : (summary.status == nil
                ? "The status summary did not include an overall state"
                : "Some services or edge data centers are degraded")
        return SettingsTrailingRow(
            title: title,
            subtitle: subtitle.map { Text($0) },
            systemImage: isOperational ? AppSymbol.success : AppSymbol.warning,
            tone: tone
        )
        .unifiedCardRow()
    }

    // MARK: - Helpers

    private func isDataCenter(_ name: String) -> Bool {
        name.contains(" - (") || (name.contains(" (") && name.hasSuffix(")"))
    }

    private func isCoreService(_ name: String) -> Bool {
        !isDataCenter(name)
    }

    private func extractIATA(_ name: String) -> String? {
        if let match = name.range(of: #"\([A-Z]{3,4}\)"#, options: .regularExpression) {
            return String(name[match])
        }
        return nil
    }

    private func sectionHeaderTitle(tab: StatusFilterTab, count: Int? = nil) -> LocalizedStringKey {
        switch tab {
        case .issues:
            return count.map { "Active Issues & Maintenance (\($0))" } ?? "Active Issues & Maintenance"
        case .services:
            return count.map { "Core Services & APIs (\($0))" } ?? "Core Services & APIs"
        case .pops:
            return count.map { "Global Edge PoP Locations (\($0))" } ?? "Global Edge PoP Locations"
        }
    }

    /// Fixed status tones: maintenance is planned (gray), degradation warns, a major outage errors.
    private func statusTone(_ status: String) -> StatusTone {
        switch status.lowercased() {
        case "operational": return .success
        case "under_maintenance": return .inactive
        case "degraded_performance", "partial_outage": return .warning
        case "major_outage": return .error
        // An unrecognised status is unknown, not healthy.
        default: return .warning
        }
    }

    private func statusBadge(_ status: String) -> some View {
        Text(statusKey(status))
            .capsuleBadge(.status(statusTone(status)))
    }

    /// Component status in the app language; an unknown value is shown as sent.
    private func statusKey(_ status: String) -> LocalizedStringKey {
        switch status.lowercased() {
        case "operational": return "Operational"
        case "degraded_performance": return "Degraded"
        case "partial_outage": return "Partial Outage"
        case "major_outage": return "Major Outage"
        case "under_maintenance": return "Maintenance"
        default: return LocalizedStringKey(status.replacingOccurrences(of: "_", with: " ").capitalized)
        }
    }

    /// Incident status in the app language; resolved incidents read as success.
    private func incidentStatusKey(_ status: String) -> LocalizedStringKey {
        switch status.lowercased() {
        case "investigating": return "Investigating"
        case "identified": return "Identified"
        case "monitoring": return "Monitoring"
        case "resolved", "postmortem": return "Resolved"
        case "scheduled": return "Scheduled"
        case "in_progress": return "In Progress"
        case "verifying": return "Verifying"
        case "completed": return "Completed"
        default: return LocalizedStringKey(status.replacingOccurrences(of: "_", with: " ").capitalized)
        }
    }

    private func incidentStatusTone(_ status: String) -> StatusTone {
        switch status.lowercased() {
        case "resolved", "postmortem", "completed": return .success
        case "scheduled": return .inactive
        default: return .warning
        }
    }

    private func incidentTone(_ status: String) -> BadgeTone {
        .status(incidentStatusTone(status))
    }
}
