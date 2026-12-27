import Charts
import MapKit
import SwiftUI

// MARK: - ZoneAnalyticsView

struct ZoneAnalyticsView: View {
    @Environment(\.themeAccent) private var themeAccent
    let zoneId: String
    let zoneName: String

    @StateObject var viewModel = ZoneAnalyticsViewModel()
    @State private var timeRange: Int = 1

    // Interactive Scrubbing States
    @State private var selectedPoint: AnalyticsDataPoint?
    @State private var selectedBandwidthPoint: AnalyticsDataPoint?
    @State var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 30, longitude: 0),
        span: MKCoordinateSpan(latitudeDelta: 120, longitudeDelta: 120)
    )
    @State var selectedCountry: String?

    init(zoneId: String, zoneName: String) {
        self.zoneId = zoneId
        self.zoneName = zoneName
    }

    var isHourlyData: Bool {
        if let first = viewModel.dataPoints.first?.dimensions {
            if let dt = first.datetime, dt.contains("T") {
                return true
            }
            if first.date != nil {
                return false
            }
        }
        return viewModel.loadedDays == 1
    }

    private var chartXRange: ClosedRange<Date> {
        if let first = viewModel.dataPoints.first,
           let last = viewModel.dataPoints.last {
            let start = dateFromString(first.dimensions.datetime ?? first.dimensions.date ?? "")
            let end = dateFromString(last.dimensions.datetime ?? last.dimensions.date ?? "")
            if start < end {
                return start ... end
            } else if start == end {
                return start.addingTimeInterval(-1800) ... end.addingTimeInterval(1800)
            }
        }
        let now = Date()
        return now ... now.addingTimeInterval(3600)
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            // 1. Unified Header & Time Range Picker Bar
            headerBar
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.top, DesignTokens.Spacing.md)
                .padding(.bottom, DesignTokens.Spacing.grid)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty {
                ScrollView {
                    VStack {
                        if let errorMessage = viewModel.errorMessage {
                            NativeErrorStateView(
                                message: errorMessage,
                                onRetry: {
                                    Task { await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange) }
                                }
                            )
                        } else {
                            NativeEmptyStateView(
                                title: "No Traffic Data",
                                systemImage: AppSymbol.traffic,
                                description: "No HTTP requests recorded for \(zoneName) in the selected time range."
                            )
                        }
                    }
                    .frame(minHeight: DesignTokens.Layout.analyticsStateMinHeight)
                    .padding(.horizontal, DesignTokens.Spacing.page)
                    .padding(.vertical, DesignTokens.Spacing.section)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange, isRefresh: true)
                }
            } else {
                ScrollView {
                    VStack(spacing: DesignTokens.Spacing.section) {
                        if let errorMessage = viewModel.errorMessage {
                            // Refresh failed but older data is on screen: say so.
                            ErrorBanner(message: errorMessage)
                        }
                        // 2. 4 Key Metrics Cards Grid
                        metricsGrid

                        requestsLineChartCard

                        bandwidthBarChartCard

                        // 5. Traffic by Country Map Section
                        if !viewModel.mapDataPoints.isEmpty {
                            trafficMapCard
                        }
                    }
                    .padding(.horizontal, DesignTokens.Spacing.page)
                    .padding(.bottom, DesignTokens.Spacing.tabBarClearance)
                    .readableContentWidth()
                    .opacity(viewModel.isLoading ? DesignTokens.Opacity.secondary : DesignTokens.Opacity.opaque)
                    .animation(DesignTokens.Motion.standard, value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange, isRefresh: true)
                }
            }
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .navigationTitle("Zone Analytics")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: .localCachePurged)) { _ in
            viewModel.resetState()
            Task { await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange, isRefresh: true) }
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange)
            }
        }
    }
}

extension ZoneAnalyticsView {
    // MARK: - 1. Header Bar

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.grid) {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                ListRowIcon(icon: AppSymbol.domain, style: .inline)
                Text(verbatim: zoneName)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: DesignTokens.Spacing.none)
            }
            .accessibilityElement(children: .combine)

            Picker("Range", selection: $timeRange) {
                Text("24h").tag(1)
                Text("7d").tag(7)
                Text("30d").tag(30)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: .infinity)
            .onChange(of: timeRange) { newValue in
                HapticManager.selection()
                selectedPoint = nil
                selectedBandwidthPoint = nil
                selectedCountry = nil
                Task {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: newValue)
                }
            }
        }
    }

    /// One card-title style for every analytics card (charts, map, insights).
    func analyticsCardTitle(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            // Fixed icon column, so every card title starts at the same x.
            ListRowIcon(icon: icon, style: .inline)
            Text(title)
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.primary)
        }
    }

    // MARK: - 2. Key Metrics Grid

    private var metricsGrid: some View {
        // Each number once: cache ratio lives on Cached Requests, saved bytes on their own tile.
        StatTileGrid(items: [
            StatTileItem(
                id: "total-requests",
                title: Text("Total Requests"),
                value: MetricFormatters.compactNumber(viewModel.totalRequests),
                systemImage: AppSymbol.requests
            ),
            StatTileItem(
                id: "cached-requests",
                title: Text("Cached Requests"),
                value: MetricFormatters.compactNumber(viewModel.totalCachedRequests),
                systemImage: AppSymbol.cache,
                caption: Text(
                    "\(viewModel.cachedRatio.formatted(.percent.precision(.fractionLength(1)))) Cache Rate"
                )
            ),
            StatTileItem(
                id: "data-transferred",
                title: Text("Data Transferred"),
                value: ByteCountFormatters.format(viewModel.totalBandwidthBytes),
                systemImage: AppSymbol.upDown
            ),
            StatTileItem(
                id: "origin-bandwidth-saved",
                title: Text("Origin Bandwidth Saved"),
                value: ByteCountFormatters.format(viewModel.totalCachedBandwidthBytes),
                systemImage: AppSymbol.pie,
                caption: Text("Edge Served")
            )
        ])
    }

    /// Shared chart-card header: title, headline value and the scrubbed date (or hint).
    private func chartCardHeader(
        title: LocalizedStringKey, icon: String, value: String?,
        unit: LocalizedStringKey, selectedDate: String?
    ) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                analyticsCardTitle(title, icon: icon)
                // No headline total here: the metric tiles above already show it.
                // The value appears only for the scrubbed point.
                if let value {
                    HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.grid) {
                        Text(verbatim: value)
                            .font(DesignTokens.Typography.title.weight(DesignTokens.Weight.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(unit)
                            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: DesignTokens.Spacing.grid)
            if let selectedDate {
                HStack(spacing: DesignTokens.Spacing.grid) {
                    Circle()
                        .fill(themeAccent)
                        .frame(width: DesignTokens.Layout.legendDot, height: DesignTokens.Layout.legendDot)
                        .accessibilityHidden(true)
                    Text(verbatim: selectedDate)
                        .monospacedDigit()
                }
                .capsuleBadge(.accent)
            } else {
                Text("Drag to Inspect")
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: DesignTokens.Layout.entryRowMinHeight)
    }

    private var requestsLineChartCard: some View {
        let maxReq = viewModel.dataPoints.map { $0.sum.requests }.max() ?? 10
        let yUpper = max(10.0, Double(maxReq) * 1.18)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
            chartCardHeader(
                title: "Requests Traffic", icon: AppSymbol.traffic,
                value: selectedPoint.map { MetricFormatters.compactNumber($0.sum.requests) },
                unit: "requests",
                selectedDate: selectedPoint.map { formattedPointDate($0) }
            )

            Chart {
                ForEach(viewModel.dataPoints) { point in
                    let ptDate = dateFromString(point.dimensions.datetime ?? point.dimensions.date ?? "")

                    AreaMark(
                        x: .value("Date", ptDate),
                        y: .value("Requests", point.sum.requests)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [themeAccent.opacity(DesignTokens.Opacity.medium), themeAccent.opacity(DesignTokens.Opacity.hidden)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)

                    LineMark(
                        x: .value("Date", ptDate),
                        y: .value("Requests", point.sum.requests)
                    )
                    .foregroundStyle(.tint)
                    .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                }

                if let selected = selectedPoint {
                    let selDate = dateFromString(selected.dimensions.datetime ?? selected.dimensions.date ?? "")
                    RuleMark(x: .value("Date", selDate))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [DesignTokens.Spacing.xs, DesignTokens.Spacing.xs]))

                    PointMark(
                        x: .value("Date", selDate),
                        y: .value("Requests", selected.sum.requests)
                    )
                    .symbol {
                        ZStack {
                            Circle()
                                .fill(.tint.opacity(DesignTokens.Opacity.muted))
                                .frame(width: DesignTokens.Layout.legendHalo, height: DesignTokens.Layout.legendHalo)
                            Circle()
                                .fill(Color(uiColor: .systemBackground))
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                                .shadow(color: themeAccent, radius: DesignTokens.Shadow.smallRadius)
                            Circle()
                                .stroke(.tint, lineWidth: DesignTokens.Stroke.thick)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                        }
                    }
                }
            }
            .id("requests_chart_\(viewModel.loadedDays)")
            .frame(height: DesignTokens.Layout.chartHeight)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [DesignTokens.Spacing.xs]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [DesignTokens.Spacing.xs]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let count = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: MetricFormatters.compactNumber(count))
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(minWidth: DesignTokens.Touch.minimum, alignment: .trailing)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: DesignTokens.Spacing.md)
                                .onChanged { value in
                                    guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        if let closest = findClosestPoint(for: date, in: viewModel.dataPoints) {
                                            if selectedPoint?.id != closest.id {
                                                HapticManager.selection()
                                                selectedPoint = closest
                                            }
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    selectedPoint = nil
                                }
                        )
                }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    private var bandwidthBarChartCard: some View {
        let maxBytes = viewModel.dataPoints.map { $0.sum.bytes }.max() ?? 1024
        let yUpper = max(1024.0, Double(maxBytes) * 1.18)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
            chartCardHeader(
                title: "Bandwidth Usage", icon: AppSymbol.upDown,
                value: selectedBandwidthPoint.map { ByteCountFormatters.format($0.sum.bytes) },
                unit: "transferred",
                selectedDate: selectedBandwidthPoint.map { formattedPointDate($0) }
            )

            Chart {
                ForEach(viewModel.dataPoints) { point in
                    let ptDate = dateFromString(point.dimensions.datetime ?? point.dimensions.date ?? "")
                    let isSelected = selectedBandwidthPoint?.id == point.id

                    BarMark(
                        x: .value("Date", ptDate),
                        y: .value("Bytes", point.sum.bytes),
                        width: .fixed(DesignTokens.Spacing.md)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: isSelected
                                ? [themeAccent.opacity(DesignTokens.Opacity.opaque), themeAccent]
                                : [themeAccent.opacity(DesignTokens.Opacity.secondary), themeAccent.opacity(DesignTokens.Opacity.nearOpaque)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous))
                }

                if let selected = selectedBandwidthPoint {
                    let selDate = dateFromString(selected.dimensions.datetime ?? selected.dimensions.date ?? "")
                    RuleMark(x: .value("Date", selDate))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [DesignTokens.Spacing.xs, DesignTokens.Spacing.xs]))
                }
            }
            .id("bandwidth_chart_\(viewModel.loadedDays)")
            .frame(height: DesignTokens.Layout.chartHeight)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [DesignTokens.Spacing.xs]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [DesignTokens.Spacing.xs]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let bytes = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: ByteCountFormatters.format(bytes))
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(minWidth: DesignTokens.Layout.valueColumnWidth, alignment: .trailing)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .simultaneousGesture(
                            DragGesture(minimumDistance: DesignTokens.Spacing.md)
                                .onChanged { value in
                                    guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        if let closest = findClosestPoint(for: date, in: viewModel.dataPoints) {
                                            if selectedBandwidthPoint?.id != closest.id {
                                                HapticManager.selection()
                                                selectedBandwidthPoint = closest
                                            }
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    selectedBandwidthPoint = nil
                                }
                        )
                }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    // MARK: - 5. Traffic by Country Map

    private var trafficMapCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.cardPadding) {
            HStack {
                analyticsCardTitle("Traffic by Country / Region", icon: AppSymbol.map)
                Spacer()
                Text("Top Traffic Origins")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            trafficMapView
                .frame(height: DesignTokens.Layout.mapHeight)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.inner, style: .continuous))
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }

    private var mapAnnotations: [MapAnnotationItem] {
        guard let maxRequests = viewModel.mapDataPoints.map({ $0.requestsCount }).max(), maxRequests > 0 else { return [] }
        return viewModel.mapDataPoints.compactMap { point in
            guard let code = point.dimensions.clientCountryName,
                  let coordinate = CountryCoordinates.map[code] else { return nil }
            let requests = point.requestsCount
            let ratio = Double(requests) / Double(maxRequests)
            let size = DesignTokens.Layout.mapMarker + DesignTokens.Layout.mapMarker * ratio
            return MapAnnotationItem(countryCode: code, coordinate: coordinate, size: size, requests: requests, ratio: ratio)
        }
    }

    private var trafficMapView: some View {
        ZStack(alignment: .bottom) {
            Map(coordinateRegion: $mapRegion, annotationItems: mapAnnotations) { item in
                MapAnnotation(coordinate: item.coordinate) {
                    Button {
                        HapticManager.selection()
                        withAnimation(DesignTokens.Motion.spring) {
                            selectedCountry = item.countryCode
                        }
                    } label: {
                        PulsingAnnotationView(item: item, isSelected: selectedCountry == item.countryCode)
                            .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Country: \(item.countryCode)"))
                    .accessibilityValue(Text("\(MetricFormatters.compactNumber(item.requests)) Requests"))
                }
            }

            if let selected = selectedCountry,
               let item = mapAnnotations.first(where: { $0.countryCode == selected }) {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                        Text("Country: \(item.countryCode)")
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(.primary)
                        Text("\(MetricFormatters.compactNumber(item.requests)) Requests")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: DesignTokens.Spacing.none)
                    Button {
                        withAnimation(DesignTokens.Motion.standard) { selectedCountry = nil }
                    } label: {
                        Image(systemName: AppSymbol.clearText)
                            .foregroundStyle(.secondary)
                            .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss country details")
                }
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .padding(.vertical, DesignTokens.Spacing.grid)
                .adaptiveCardSurface(cornerRadius: DesignTokens.Radius.inner)
                .shadow(color: Color.primary.opacity(DesignTokens.Opacity.faint),
                        radius: DesignTokens.Shadow.cardRadius, x: 0, y: DesignTokens.Shadow.yOffsetRaised)
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.grid)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - 6. Performance Insights Card
}
