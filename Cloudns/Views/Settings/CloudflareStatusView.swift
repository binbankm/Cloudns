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
        viewModel.summary?.components ?? []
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
        VStack(spacing: 0) {
            // Segmented Picker Header
            Picker("Category", selection: $selectedTab) {
                Text(viewModel.hasFetchedData ? "Issues (\(issuesComponents.count))" : "Issues").tag(StatusFilterTab.issues)
                Text(viewModel.hasFetchedData ? "Services (\(servicesComponents.count))" : "Services").tag(StatusFilterTab.services)
                Text(viewModel.hasFetchedData ? "PoPs (\(popsComponents.count))" : "PoPs").tag(StatusFilterTab.pops)
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(.horizontal, LayoutSpacing.page)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemGroupedBackground))
            .onChange(of: selectedTab) { _ in
                HapticManager.selection()
            }

            contentView
        }
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Services or PoPs"
        )
        .keyboardDismissible()
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("System Status")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let url = URL(string: "https://www.cloudflarestatus.com") {
                    Link(destination: url) {
                        Image(systemName: AppSymbol.openInSafari)
                            .accessibilityLabel("Open Statuspage in Browser")
                    }
                }
            }
        }
        .refreshable {
            await viewModel.fetchStatus()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchStatus()
                // Default to services tab if 0 active issues
                if let summary = viewModel.summary, let comps = summary.components {
                    let issueCount = comps.filter { $0.status.lowercased() != "operational" }.count
                    if issueCount == 0 && (summary.incidents?.isEmpty ?? true) {
                        selectedTab = .services
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            if let summary = viewModel.summary {
                // MARK: - Overall Banner

                if searchText.isEmpty {
                    Section {
                        overallStatusRow(summary: summary)
                    }
                }

                // MARK: - Active Incidents (if any)

                if let incidents = summary.incidents, !incidents.isEmpty, searchText.isEmpty {
                    Section {
                        ForEach(incidents) { inc in
                            incidentRow(inc)
                        }
                    } header: {
                        Text("Official Incidents (\(incidents.count))")
                    }
                }

                // MARK: - Displayed Component List

                if !displayedComponents.isEmpty {
                    Section {
                        ForEach(displayedComponents) { comp in
                            componentRow(comp)
                        }
                    } header: {
                        Text(sectionHeaderTitle(tab: selectedTab, count: displayedComponents.count))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading System Status…",
            error: (viewModel.summary == nil) ? viewModel.errorMessage : nil,
            // Not while incidents are on screen: the overlay would cover them.
            isEmpty: viewModel.hasFetchedData && displayedComponents.isEmpty && searchText.isEmpty
                && (viewModel.summary?.incidents?.isEmpty ?? true),
            empty: emptyConfig,
            searchQuery: (viewModel.hasFetchedData && displayedComponents.isEmpty && !searchText.isEmpty) ? searchText : nil,
            onRetry: {
                Task { await viewModel.fetchStatus() }
            }
        )
    }

    /// The issues tab gets the all-clear state; an empty services/PoPs list (a summary
    /// that carried no components) is a plain not-found, not a claim that all is well.
    private var emptyConfig: EmptyStateConfig {
        if selectedTab == .issues, viewModel.summary != nil {
            return EmptyStateConfig(
                title: "All Systems Operational",
                systemImage: AppSymbol.certificate,
                description: "No degraded services or active outages detected right now."
            )
        }
        return EmptyStateConfig(title: "Not Found", systemImage: AppSymbol.antenna)
    }

    // MARK: - Component Row View

    private func componentRow(_ comp: CFComponentItem) -> some View {
        let tone = statusTone(comp.status)
        // No subtitle: a PoP name already carries its airport code ("… - (SJC)").
        return IconListRow(
            title: Text(verbatim: comp.name),
            systemImage: comp.status.lowercased() == "under_maintenance" ? AppSymbol.clock : tone.symbol,
            tone: tone
        ) {
            statusBadge(comp.status)
        }
    }

    // MARK: - Incident Row View

    private func incidentRow(_ inc: CFIncidentItem) -> some View {
        // Icon and badge share one tone, so a resolved incident is not drawn as a warning.
        IconListRow(
            title: Text(verbatim: inc.name),
            subtitle: incidentUpdatedText(inc),
            systemImage: AppSymbol.cloudflareIncident,
            tone: incidentStatusTone(inc.status)
        ) {
            Text(incidentStatusKey(inc.status))
                .capsuleBadge(incidentTone(inc.status))
        }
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
            : Text(verbatim: summary.status?.description ?? "")
        let subtitle: LocalizedStringKey = isOperational
            ? "Cloudflare Global Network & Edge Services Normal"
            : "Some services or edge data centers are degraded"
        return IconListRow(
            title: title,
            subtitle: Text(subtitle),
            systemImage: isOperational ? AppSymbol.success : AppSymbol.warning,
            tone: tone
        )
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

    private func sectionHeaderTitle(tab: StatusFilterTab, count: Int) -> LocalizedStringKey {
        switch tab {
        case .issues:
            return "Active Issues & Maintenance (\(count))"
        case .services:
            return "Core Services & APIs (\(count))"
        case .pops:
            return "Global Edge PoP Locations (\(count))"
        }
    }

    /// Fixed status tones: maintenance is planned (gray), degradation warns, a major outage errors.
    private func statusTone(_ status: String) -> StatusTone {
        switch status.lowercased() {
        case "under_maintenance": return .inactive
        case "degraded_performance", "partial_outage": return .warning
        case "major_outage": return .error
        default: return .success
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
        default: return LocalizedStringKey(status.capitalized)
        }
    }

    private func incidentStatusTone(_ status: String) -> StatusTone {
        switch status.lowercased() {
        case "resolved", "postmortem": return .success
        default: return .warning
        }
    }

    private func incidentTone(_ status: String) -> BadgeTone {
        .status(incidentStatusTone(status))
    }
}
