import SwiftUI

// MARK: - ZonesListView

// Apple HIG Compliant Domain Management View (iOS 16.0+)

struct ZonesListView: View {
    @StateObject private var viewModel = ZonesViewModel()
    @State private var searchText = ""
    @State private var zoneToDelete: Zone?
    @State private var showingDeleteAlert = false
    @State private var showAddZoneSheet = false
    /// Starred domains, most recently starred first; refreshed on appear so a star
    /// toggled on the detail page is reflected when returning to the list.
    @State private var favoriteIds: [String] = []

    /// Search results with favourites pinned first (in star order), the rest in list order.
    private var displayedZones: [Zone] {
        let zones = viewModel.filteredZones(query: searchText)
        guard !favoriteIds.isEmpty else { return zones }
        let byId = Dictionary(zones.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pinned = favoriteIds.compactMap { byId[$0] }
        let pinnedIds = Set(pinned.map(\.id))
        return pinned + zones.filter { !pinnedIds.contains($0.id) }
    }

    private func toggleFavorite(_ zone: Zone) {
        HapticManager.selection()
        FavoriteZonesManager.shared.toggle(zoneId: zone.id)
        favoriteIds = FavoriteZonesManager.shared.favoriteZoneIds
    }

    let embeddedInNavigation: Bool

    init(embeddedInNavigation: Bool = false) {
        self.embeddedInNavigation = embeddedInNavigation
    }

    var body: some View {
        if embeddedInNavigation {
            contentView
                .navigationBarTitleDisplayMode(.inline)
        } else {
            NavigationStack {
                contentView
                    .navigationBarTitleDisplayMode(.large)
            }
        }
    }

    private var contentView: some View {
        // Unified card page (radius-18 card, page margin 16) like the other
        // tab roots; search, refresh and the state overlay are unchanged.
        UnifiedCardPage(onRefresh: { await viewModel.fetchZones(isRefresh: true) }) {
            if !displayedZones.isEmpty {
                zonesCard
            } else if viewModel.hasFetchedData && !viewModel.zones.isEmpty && viewModel.canLoadMore {
                // Search matched nothing on the loaded pages, but more pages are
                // still coming (or failed): keep the load-more row reachable
                // instead of a blank page under a "no results" claim.
                UnifiedCardGroup { loadMoreRow }
            }
        }
        .keyboardDismissible()
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Domains…",
            error: viewModel.zones.isEmpty ? viewModel.errorMessage : nil,
            isEmpty: viewModel.hasFetchedData && viewModel.zones.isEmpty,
            empty: .init(
                title: "No Domains Found",
                systemImage: AppSymbol.domain,
                description: "Add your first domain to start managing DNS records and Cloudflare edge services.",
                actionTitle: "Add Domain",
                action: { showAddZoneSheet = true }
            ),
            // Only claim "no results" once every page is loaded; search pulls the rest.
            searchQuery: (viewModel.hasFetchedData && displayedZones.isEmpty && !searchText.isEmpty
                && !viewModel.canLoadMore && !viewModel.loadMoreFailed) ? searchText : nil,
            onRetry: { Task { await viewModel.fetchZones(isRefresh: true) } }
        )
        .expandableSearch(
            text: $searchText,
            prompt: "Search Domains"
        )
        .navigationTitle("My Domains")
        .stableNavigationBarBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    viewModel.addZoneError = nil
                    showAddZoneSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Domain")
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showAddZoneSheet) {
            AddZoneView(viewModel: viewModel, isPresented: $showAddZoneSheet)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .onReceive(NotificationCenter.default.publisher(for: .zoneCreated)) { _ in
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zoneDeleted)) { _ in
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .zoneUpdated)) { _ in
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cloudflareAccountChanged)) { _ in
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .accountSwitched)) { _ in
            viewModel.resetState()
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .localCachePurged)) { _ in
            viewModel.resetState()
            Task { await viewModel.fetchZones(isRefresh: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appWillEnterForeground)) { _ in
            if viewModel.isStale {
                Task { await viewModel.fetchZones(isRefresh: true) }
            }
        }
        .onChange(of: searchText) { query in
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Task { await viewModel.loadAllZonesForSearch() }
            }
        }
        .onAppear {
            favoriteIds = FavoriteZonesManager.shared.favoriteZoneIds
            if !viewModel.zones.isEmpty && viewModel.sparklines.isEmpty {
                viewModel.fetchBatchSparklines(for: viewModel.zones)
            }
        }
        .task {
            if !viewModel.hasFetchedData || viewModel.isStale {
                await viewModel.fetchZones()
            }
        }
        .confirmationDialog(
            "Delete Domain",
            isPresented: $showingDeleteAlert,
            titleVisibility: .visible,
            presenting: zoneToDelete
        ) { zone in
            Button("Delete \(zone.name)", role: .destructive) {
                HapticManager.destructive()
                Task {
                    await viewModel.deleteZone(zoneId: zone.id)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { zone in
            Text("Are you sure you want to delete \(zone.name) from your Cloudflare account? This action cannot be undone.")
        }
    }

    // MARK: - Subviews

    /// All domains in one radius-18 card. A card page has no swipe actions,
    /// so favorite / copy / delete live in the long-press menu (as before)
    /// and as VoiceOver custom actions on the row.
    private var zonesCard: some View {
        UnifiedCardGroup {
            ForEach(Array(displayedZones.enumerated()), id: \.element.id) { index, zone in
                zoneRow(zone)
                if index < displayedZones.count - 1 || (viewModel.canLoadMore && viewModel.hasFetchedData) {
                    UnifiedCardDivider()
                }
            }

            if viewModel.canLoadMore && viewModel.hasFetchedData {
                loadMoreRow
            }
        }
    }

    private func zoneRow(_ zone: Zone) -> some View {
        NavigationLink {
            ZoneDetailView(zone: zone)
        } label: {
            HStack(spacing: DesignTokens.Spacing.md) {
                ZoneRowView(
                    zone: zone,
                    sparkline: viewModel.sparklines[zone.id],
                    isFavorite: favoriteIds.contains(zone.id)
                )
                RowChevron()
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                toggleFavorite(zone)
            } label: {
                if favoriteIds.contains(zone.id) {
                    Label("Remove from Favorites", systemImage: AppSymbol.favoriteSelected)
                } else {
                    Label("Add to Favorites", systemImage: AppSymbol.favorite)
                }
            }

            Button {
                copyToClipboard(zone.name, toast: "Domain Copied")
            } label: {
                Label("Copy Domain", systemImage: AppSymbol.copy)
            }

            Divider()

            Button(role: .destructive) {
                zoneToDelete = zone
                showingDeleteAlert = true
            } label: {
                Label("Delete Domain", systemImage: AppSymbol.delete)
            }
        }
        .accessibilityAction(named: Text(favoriteIds.contains(zone.id) ?
                LocalizedStringKey("Remove from Favorites") : LocalizedStringKey("Add to Favorites"))) {
            toggleFavorite(zone)
        }
        .accessibilityAction(named: Text("Copy Domain")) {
            copyToClipboard(zone.name, toast: "Domain Copied")
        }
        .accessibilityAction(named: Text("Delete Domain")) {
            zoneToDelete = zone
            showingDeleteAlert = true
        }
    }

    @ViewBuilder
    private var loadMoreRow: some View {
        if viewModel.loadMoreFailed {
            Button {
                Task { await viewModel.loadMoreZones() }
            } label: {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Image(systemName: AppSymbol.warning)
                        .foregroundStyle(StatusTone.warning.textColor)
                        .accessibilityHidden(true)
                    Text("Couldn't load this section. Pull to refresh.")
                        .font(DesignTokens.Typography.subheadline)
                        .multilineTextAlignment(.leading)
                    Spacer()
                    // The row retries the page fetch; a chevron promised navigation.
                    Text("Retry")
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(.tint)
                }
                .unifiedCardRow()
            }
            .buttonStyle(.plain)
        } else {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .unifiedCardRow()
            .onAppear {
                Task { await viewModel.loadMoreZones() }
            }
        }
    }
}

// MARK: - ZoneRowView

struct ZoneRowView: View {
    let zone: Zone
    let sparkline: ZoneSparklineCache?
    let isFavorite: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.themeAccent) private var themeAccent

    init(zone: Zone, sparkline: ZoneSparklineCache? = nil, isFavorite: Bool = false) {
        self.zone = zone
        self.sparkline = sparkline
        self.isFavorite = isFavorite
    }

    var body: some View {
        HStack(alignment: .center, spacing: DesignTokens.Spacing.md) {
            // One row everywhere (list + dashboard recent): theme-colored domain glyph,
            // plan underneath, status capsule beside the name when not simply active.
            IconListRow(
                title: Text(verbatim: zone.name),
                // An unknown plan is not information (same rule as the detail
                // header chip); only a determined plan earns the subtitle.
                subtitle: planSubtitle,
                systemImage: AppIcon.domains.symbol
            ) {
                if zone.paused {
                    Text("Paused")
                        .capsuleBadge(.status(.inactive))
                } else if zone.status.lowercased() != "active" {
                    // Pending / initializing / moved / deleted: the list must
                    // not read as healthy just because it is not pending.
                    APIValueLabel.text(zone.status)
                        .capsuleBadge(.warning)
                }
                if (zone.developmentMode ?? 0) > 0 {
                    Text("Dev Mode")
                        .capsuleBadge(.warning)
                }
                if isFavorite {
                    Image(systemName: AppSymbol.favoriteSelected)
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(themeAccent)
                        .accessibilityLabel(Text("Favorites"))
                }
            }

            // At accessibility sizes — or when status badges already compete for
            // the row — the sparkline would squeeze the domain name into
            // truncation; the name wins.
            if dynamicTypeSize < .accessibility1 && !zone.paused
                && zone.status.lowercased() == "active" && (zone.developmentMode ?? 0) == 0
                && (sparkline?.points.count ?? 0) > 1 {
                ZoneRowSparklineView(zoneId: zone.id, cached: sparkline)
            }
        }
        // No extra vertical padding: the card row box (`unifiedCardRow`, or
        // `CardRows` on the dashboard) owns the row's vertical metrics, so
        // this row is the same height in both places.
    }

    private var planSubtitle: Text? {
        guard let plan = zone.plan, plan.displayName != PlanTier.unknown.displayName else { return nil }
        return Text(verbatim: plan.displayName)
    }
}

// MARK: - ZoneTrafficSparklineView

public struct ZoneTrafficSparklineView: View {
    let data: [Double]
    let lineColor: Color?
    let lineWidth: CGFloat
    let showGradientFill: Bool

    public init(
        data: [Double],
        lineColor: Color? = nil,
        lineWidth: CGFloat? = nil,
        showGradientFill: Bool = true
    ) {
        self.data = data
        self.lineColor = lineColor
        self.lineWidth = lineWidth ?? DesignTokens.Stroke.thick
        self.showGradientFill = showGradientFill
    }

    @Environment(\.themeAccent) private var themeAccent

    public var body: some View {
        let lineColor = lineColor ?? themeAccent
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let height = max(1, proxy.size.height)
            let validValues = data.map { max(0, $0) }
            let points = normalizedPoints(for: validValues, in: CGSize(width: width, height: height))

            ZStack {
                if showGradientFill && points.count > 1 {
                    path(for: points, closedToBottom: true, height: height, width: width)
                        .fill(
                            LinearGradient(
                                colors: [lineColor.opacity(DesignTokens.Opacity.medium), lineColor.opacity(DesignTokens.Opacity.hidden)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

                if points.count > 1 {
                    path(for: points, closedToBottom: false, height: height, width: width)
                        .stroke(
                            LinearGradient(
                                colors: [lineColor.opacity(DesignTokens.Opacity.secondary), lineColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                        )
                        .shadow(color: lineColor.opacity(DesignTokens.Opacity.medium),
                                radius: DesignTokens.Shadow.smallRadius, x: 0, y: DesignTokens.Shadow.yOffsetSmall)

                    if let last = points.last {
                        Circle()
                            .fill(Color(uiColor: .systemBackground))
                            .frame(width: DesignTokens.Layout.statusDotInner, height: DesignTokens.Layout.statusDotInner)
                            .shadow(color: lineColor, radius: DesignTokens.Shadow.smallRadius)
                            .position(last)
                    }
                }
                // No data: draw nothing rather than a placeholder line that looks like a flat trend.
            }
            .clipped()
        }
    }

    private func normalizedPoints(for values: [Double], in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }

        let maxVal = values.max() ?? 1.0
        let minVal = values.min() ?? 0.0
        let range = max(maxVal - minVal, 1.0)

        let horizontalPadding: CGFloat = DesignTokens.Spacing.xxs
        let usableWidth = max(1, size.width - horizontalPadding * 2)
        let stepX = usableWidth / CGFloat(values.count - 1)

        let usableHeight = size.height * 0.70
        let offsetY = size.height * 0.15

        return values.enumerated().map { index, val in
            let normY = (val - minVal) / range
            let y = size.height - (CGFloat(normY) * usableHeight + offsetY)
            let x = horizontalPadding + CGFloat(index) * stepX
            return CGPoint(x: x, y: y)
        }
    }

    private func path(for points: [CGPoint], closedToBottom: Bool, height: CGFloat, width: CGFloat) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }

        path.move(to: points[0])

        for i in 1 ..< points.count {
            let p0 = points[i - 1]
            let p1 = points[i]
            let midPoint = CGPoint(x: (p0.x + p1.x) / 2, y: (p0.y + p1.y) / 2)
            let controlPoint1 = CGPoint(x: (midPoint.x + p0.x) / 2, y: p0.y)
            let controlPoint2 = CGPoint(x: (midPoint.x + p1.x) / 2, y: p1.y)

            path.addCurve(to: midPoint, control1: controlPoint1, control2: CGPoint(x: midPoint.x, y: p0.y))
            path.addCurve(to: p1, control1: CGPoint(x: midPoint.x, y: p1.y), control2: controlPoint2)
        }

        if closedToBottom {
            path.addLine(to: CGPoint(x: points.last?.x ?? width, y: height))
            path.addLine(to: CGPoint(x: points[0].x, y: height))
            path.closeSubpath()
        }

        return path
    }
}

// MARK: - ZoneRowSparklineView

public struct ZoneRowSparklineView: View {
    @Environment(\.themeAccent) private var themeAccent

    let zoneId: String
    let cached: ZoneSparklineCache?

    public init(zoneId: String, cached: ZoneSparklineCache? = nil) {
        self.zoneId = zoneId
        self.cached = cached
    }

    public var body: some View {
        let points = cached?.points ?? []
        let total = cached?.totalRequests ?? 0

        HStack(spacing: DesignTokens.Spacing.sm) {
            ZoneTrafficSparklineView(
                data: points,
                lineColor: themeAccent,
                lineWidth: DesignTokens.Stroke.medium
            )
            .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Icon.tile)

            if total > 0 {
                Text(formatMetric(total))
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .accessibilityHidden(true)
    }

    private func formatMetric(_ value: Int) -> String {
        if value >= 1_000_000 {
            return "\((Double(value) / 1_000_000.0).formatted(.number.precision(.fractionLength(1))))M"
        } else if value >= 1_000 {
            return "\((Double(value) / 1_000.0).formatted(.number.precision(.fractionLength(1))))K"
        } else {
            return value.formatted(.number)
        }
    }
}

// MARK: - ZoneSparklineCache

public struct ZoneSparklineCache: Codable, Sendable {
    public let points: [Double]
    public let totalRequests: Int

    public init(points: [Double], totalRequests: Int) {
        self.points = points
        self.totalRequests = totalRequests
    }
}
