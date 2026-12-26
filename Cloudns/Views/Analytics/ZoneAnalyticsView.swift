import Charts
import MapKit
import SwiftUI

// MARK: - ZoneAnalyticsView

// Apple HIG Compliant Cloudflare Zone Analytics, Swift Charts & Geolocation Map (iOS 16.0+)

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
        VStack(spacing: 0) {
            // 1. Unified Header & Time Range Picker Bar
            headerBar
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 12)

            if !viewModel.hasFetchedData && viewModel.isLoading {
                NativeLoadingStateView(message: "Loading Analytics…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.hasFetchedData && viewModel.dataPoints.isEmpty {
                ScrollView {
                    VStack {
                        Spacer(minLength: 40)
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
                        Spacer(minLength: 80)
                    }
                    .frame(minHeight: 450)
                    .padding(.horizontal, 16)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange, isRefresh: true)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        if let errorMessage = viewModel.errorMessage {
                            // Refresh failed but older data is on screen: say so.
                            HStack(spacing: 8) {
                                Image(systemName: AppSymbol.warning)
                                    .foregroundStyle(StatusTone.error.textColor)
                                    .accessibilityHidden(true)
                                ErrorMessageText(errorMessage, font: .caption, alignment: .leading)
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .adaptiveCardSurface()
                        }
                        // 2. 4 Key Metrics Cards Grid
                        metricsGrid

                        requestsLineChartCard

                        bandwidthBarChartCard

                        // 5. Traffic by Country Map Section
                        if !viewModel.mapDataPoints.isEmpty {
                            trafficMapCard
                        }

                        // 6. CDN Origin Savings Summary Card
                        insightsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .opacity(viewModel.isLoading ? 0.6 : 1.0)
                    .animation(.easeInOut(duration: 0.2), value: viewModel.isLoading)
                }
                .refreshable {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: timeRange, isRefresh: true)
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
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
        VStack(spacing: 12) {
            ResourceHeaderCard(systemImage: AppSymbol.domain, title: zoneName)

            Picker("Range", selection: $timeRange) {
                Text("24h").tag(1)
                Text("7d").tag(7)
                Text("30d").tag(30)
            }
            .pickerStyle(.segmented)
            .onChange(of: timeRange) { newValue in
                HapticManager.selection()
                selectedPoint = nil
                selectedBandwidthPoint = nil
                Task {
                    await viewModel.fetchAnalytics(zoneTag: zoneId, days: newValue)
                }
            }
        }
    }

    /// One card-title style for every analytics card (charts, map, insights).
    func analyticsCardTitle(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themeAccent)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
        }
    }

    // MARK: - 2. Key Metrics Grid

    private var metricsGrid: some View {
        StatTileGrid(items: [
            StatTileItem(
                id: "total-requests",
                title: Text("Total Requests"),
                value: MetricFormatters.compactNumber(viewModel.totalRequests),
                systemImage: AppSymbol.requests,
                caption: Text("\(ByteCountFormatters.format(viewModel.totalBandwidthBytes)) Transferred")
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
                id: "cache-hit-ratio",
                title: Text("Cache Hit Ratio"),
                value: viewModel.cachedRatio.formatted(.percent.precision(.fractionLength(1))),
                systemImage: AppSymbol.pie,
                caption: Text("Edge Served")
            ),
            StatTileItem(
                id: "data-transferred",
                title: Text("Data Transferred"),
                value: ByteCountFormatters.format(viewModel.totalBandwidthBytes),
                systemImage: AppSymbol.upDown,
                caption: Text("\(ByteCountFormatters.format(viewModel.totalCachedBandwidthBytes)) Saved by Cache")
            )
        ])
    }

    private var requestsLineChartCard: some View {
        let maxReq = viewModel.dataPoints.map { $0.sum.requests }.max() ?? 10
        let yUpper = max(10.0, Double(maxReq) * 1.18)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    analyticsCardTitle("Requests Traffic", icon: AppSymbol.traffic)

                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(verbatim: MetricFormatters.compactNumber(selectedPoint?.sum.requests ?? viewModel.totalRequests))
                            .font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(selectedPoint != nil ? LocalizedStringKey("requests") : LocalizedStringKey("total"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let selected = selectedPoint {
                    let dateStr = formattedPointDate(selected)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(themeAccent)
                            .frame(width: 6, height: 6)
                        Text(verbatim: dateStr)
                            .monospacedDigit()
                    }
                    .capsuleBadge(.accent)
                } else {
                    Text("Drag to Inspect")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 48)

            Chart {
                ForEach(viewModel.dataPoints) { point in
                    let ptDate = dateFromString(point.dimensions.datetime ?? point.dimensions.date ?? "")

                    AreaMark(
                        x: .value("Date", ptDate),
                        y: .value("Requests", point.sum.requests)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [themeAccent.opacity(0.32), themeAccent.opacity(0.01)],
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
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                }

                if let selected = selectedPoint {
                    let selDate = dateFromString(selected.dimensions.datetime ?? selected.dimensions.date ?? "")
                    RuleMark(x: .value("Date", selDate))
                        .foregroundStyle(themeAccent.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))

                    PointMark(
                        x: .value("Date", selDate),
                        y: .value("Requests", selected.sum.requests)
                    )
                    .symbol {
                        ZStack {
                            Circle()
                                .fill(.tint.opacity(0.25))
                                .frame(width: 16, height: 16)
                            Circle()
                                .fill(Color(uiColor: .systemBackground))
                                .frame(width: 8, height: 8)
                                .shadow(color: themeAccent, radius: 4)
                            Circle()
                                .stroke(.tint, lineWidth: 2)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
            }
            .id("requests_chart_\(viewModel.loadedDays)")
            .frame(height: 220)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    if let count = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: MetricFormatters.compactNumber(count))
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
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
        .padding(16)
        .adaptiveCardSurface()
    }

    private var bandwidthBarChartCard: some View {
        let maxBytes = viewModel.dataPoints.map { $0.sum.bytes }.max() ?? 1024
        let yUpper = max(1024.0, Double(maxBytes) * 1.18)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    analyticsCardTitle("Bandwidth Usage", icon: AppSymbol.upDown)

                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(verbatim: ByteCountFormatters.format(selectedBandwidthPoint?.sum.bytes ?? viewModel.totalBandwidthBytes))
                            .font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(selectedBandwidthPoint != nil ? LocalizedStringKey("transferred") : LocalizedStringKey("total"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let selected = selectedBandwidthPoint {
                    let dateStr = formattedPointDate(selected)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(themeAccent)
                            .frame(width: 6, height: 6)
                        Text(verbatim: dateStr)
                            .monospacedDigit()
                    }
                    .capsuleBadge(.accent)
                } else {
                    Text("Drag to Inspect")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 48)

            Chart {
                ForEach(viewModel.dataPoints) { point in
                    let ptDate = dateFromString(point.dimensions.datetime ?? point.dimensions.date ?? "")
                    let isSelected = selectedBandwidthPoint?.id == point.id

                    BarMark(
                        x: .value("Date", ptDate),
                        y: .value("Bytes", point.sum.bytes),
                        width: .fixed(8)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: isSelected
                                ? [themeAccent.opacity(0.95), themeAccent]
                                : [themeAccent.opacity(0.65), themeAccent.opacity(0.85)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }

                if let selected = selectedBandwidthPoint {
                    let selDate = dateFromString(selected.dimensions.datetime ?? selected.dimensions.date ?? "")
                    RuleMark(x: .value("Date", selDate))
                        .foregroundStyle(themeAccent.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }
            }
            .id("bandwidth_chart_\(viewModel.loadedDays)")
            .frame(height: 200)
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel(
                        format: isHourlyData ? DateFormatters.chartXAxisHourly : DateFormatters.chartXAxisDaily,
                        collisionResolution: .greedy
                    )
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(0.2))
                    if let bytes = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: ByteCountFormatters.format(bytes))
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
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
        .padding(16)
        .adaptiveCardSurface()
    }

    // MARK: - 5. Traffic by Country Map

    private var trafficMapCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                analyticsCardTitle("Traffic by Country / Region", icon: AppSymbol.map)
                Spacer()
                Text("Top Traffic Origins")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            trafficMapView
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: CardStyle.innerCornerRadius, style: .continuous))
        }
        .padding(16)
        .adaptiveCardSurface()
    }

    private var mapAnnotations: [MapAnnotationItem] {
        guard let maxRequests = viewModel.mapDataPoints.map({ $0.requestsCount }).max(), maxRequests > 0 else { return [] }
        return viewModel.mapDataPoints.compactMap { point in
            guard let code = point.dimensions.clientCountryName,
                  let coordinate = CountryCoordinates.map[code] else { return nil }
            let requests = point.requestsCount
            let ratio = Double(requests) / Double(maxRequests)
            let size = 12.0
            return MapAnnotationItem(countryCode: code, coordinate: coordinate, size: size, requests: requests, ratio: ratio)
        }
    }

    private var trafficMapView: some View {
        ZStack(alignment: .bottom) {
            Map(coordinateRegion: $mapRegion, annotationItems: mapAnnotations) { item in
                MapAnnotation(coordinate: item.coordinate) {
                    Button {
                        HapticManager.selection()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                            selectedCountry = item.countryCode
                        }
                    } label: {
                        PulsingAnnotationView(item: item, isSelected: selectedCountry == item.countryCode)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                withAnimation(.easeInOut) { selectedCountry = nil }
            } label: {
                Color.clear
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(selectedCountry != nil)

            if let selected = selectedCountry,
               let item = mapAnnotations.first(where: { $0.countryCode == selected }) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Country: \(item.countryCode)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("\(MetricFormatters.compactNumber(item.requests)) Requests")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.easeInOut) { selectedCountry = nil }
                    } label: {
                        Image(systemName: AppSymbol.clearText)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss country details")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .adaptiveCardSurface(cornerRadius: CardStyle.innerCornerRadius)
                .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - 6. Performance Insights Card
}
