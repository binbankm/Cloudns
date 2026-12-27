import Charts
import SwiftUI

// MARK: - Charts

extension PagesAnalyticsView {
    // MARK: - 3. Functions Invocations Line Chart

    var functionsLineChartCard: some View {
        let maxReq = viewModel.dataPoints.map { $0.requests }.max() ?? 10
        let yUpper = max(10.0, Double(maxReq) * 1.18)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: AppSymbol.traffic)
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(themeAccent)
                            .accessibilityHidden(true)
                        Text("Functions Traffic")
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    }

                    HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.sm) {
                        Text(verbatim: MetricFormatters.compactNumber(selectedPoint?.requests ?? viewModel.totalRequests))
                            .font(DesignTokens.Typography.title.weight(DesignTokens.Weight.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScaleTight)
                        Text(selectedPoint != nil ? LocalizedStringKey("requests") : LocalizedStringKey("total"))
                            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if let selected = selectedPoint, selected.errors > 0 {
                            Text("(\(selected.errors) errors)")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                                .foregroundStyle(StatusTone.error.textColor)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }

                Spacer()

                if let selected = selectedPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(DesignTokens.Typography.caption2.monospacedDigit().weight(DesignTokens.Weight.semibold))
                        .capsuleBadge(.accent)
                } else {
                    Text("Drag to Inspect")
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .frame(minHeight: DesignTokens.Layout.chartReadoutMinHeight)

            Chart {
                ForEach(viewModel.dataPoints) { pt in
                    AreaMark(
                        x: .value("Time", pt.date),
                        y: .value("Requests", pt.requests)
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
                        x: .value("Time", pt.date),
                        y: .value("Requests", pt.requests)
                    )
                    .foregroundStyle(themeAccent)
                    .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)

                    if pt.errors > 0 {
                        BarMark(
                            x: .value("Time", pt.date),
                            y: .value("Errors", pt.errors),
                            width: .fixed(6)
                        )
                        .foregroundStyle(StatusTone.error.color.opacity(DesignTokens.Opacity.nearOpaque))
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.small, style: .continuous))
                    }
                }

                if let selected = selectedPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("Requests", selected.requests)
                    )
                    .symbol {
                        ZStack {
                            Circle()
                                .fill(themeAccent.opacity(DesignTokens.Opacity.muted))
                                .frame(width: DesignTokens.Layout.legendHalo, height: DesignTokens.Layout.legendHalo)
                            Circle()
                                .fill(Color.white)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                                .shadow(color: themeAccent, radius: DesignTokens.Shadow.smallRadius)
                            Circle()
                                .stroke(themeAccent, lineWidth: DesignTokens.Stroke.thick)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                        }
                    }
                }
            }
            .id("pages_functions_\(viewModel.loadedDays)")
            .frame(height: DesignTokens.Layout.chartHeight)
            .accessibilityLabel(Text("Functions Traffic"))
            .accessibilityValue(Text(verbatim: MetricFormatters.compactNumber(viewModel.totalRequests)))
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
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
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let count = value.as(Int.self) {
                        AxisValueLabel {
                            Text(verbatim: MetricFormatters.compactNumber(count))
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: DesignTokens.Touch.minimum, alignment: .trailing)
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
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        if let closest = findClosestWorkerPoint(for: date, in: viewModel.dataPoints) {
                                            if selectedPoint?.id != closest.id {
                                                HapticManager.impact(.light)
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

    // MARK: - 4. CPU Execution Latency Chart

    var cpuLatencyLineChartCard: some View {
        let maxCpu = viewModel.dataPoints.map { max($0.cpuP50, $0.cpuP99) }.max() ?? 10.0
        let yUpper = max(2.0, maxCpu * 1.18)

        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        Image(systemName: AppSymbol.workers)
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(themeAccent)
                            .accessibilityHidden(true)
                        Text("CPU Execution Time")
                            .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    }

                    if let selected = selectedCpuPoint {
                        HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.md) {
                            Text("\(selected.cpuP50.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text("P50")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                                .foregroundStyle(.secondary)

                            Text("•")
                                .foregroundStyle(.secondary)

                            Text("\(selected.cpuP99.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                                .foregroundStyle(StatusTone.warning.textColor)
                            Text("P99")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.bold))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.md) {
                            Text("\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                                .foregroundStyle(.primary)
                            Text("avg P50")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                                .foregroundStyle(.secondary)

                            Text("•")
                                .foregroundStyle(.secondary)

                            Text("\(viewModel.maxCpuP99.formatted(.number.precision(.fractionLength(2)))) ms")
                                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.bold).monospacedDigit())
                                .foregroundStyle(StatusTone.warning.textColor)
                            Text("max P99")
                                .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                if let selected = selectedCpuPoint {
                    let dateStr = formattedPointDate(selected)
                    Text(verbatim: dateStr)
                        .font(DesignTokens.Typography.caption2.monospacedDigit().weight(DesignTokens.Weight.semibold))
                        .capsuleBadge(.accent)
                } else {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        Label("P50", systemImage: AppSymbol.legendDot)
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(themeAccent)
                        Label("P99", systemImage: AppSymbol.legendDot)
                            .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium))
                            .foregroundStyle(StatusTone.warning.textColor)
                    }
                }
            }
            .frame(minHeight: DesignTokens.Layout.chartReadoutMinHeight)

            Chart {
                // Separate series per contiguous sampled run: without it
                // Swift Charts joins P50/P99 into one zigzag, and idle
                // buckets (cpu == 0, no sample) drag the line to zero.
                ForEach(Array(cpuSegments(\.cpuP50).enumerated()), id: \.offset) { segment in
                    ForEach(segment.element) { pt in
                        if segment.element.count == 1 {
                            PointMark(x: .value("Time", pt.date), y: .value("CPU P50", pt.cpuP50))
                                .foregroundStyle(themeAccent)
                                .symbolSize(36)
                        } else {
                            LineMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P50", pt.cpuP50),
                                series: .value("Series", "P50-\(segment.offset)")
                            )
                            .foregroundStyle(themeAccent)
                            .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.chart, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.linear)
                        }
                    }
                }
                ForEach(Array(cpuSegments(\.cpuP99).enumerated()), id: \.offset) { segment in
                    ForEach(segment.element) { pt in
                        if segment.element.count == 1 {
                            PointMark(x: .value("Time", pt.date), y: .value("CPU P99", pt.cpuP99))
                                .foregroundStyle(StatusTone.warning.textColor)
                                .symbolSize(36)
                        } else {
                            LineMark(
                                x: .value("Time", pt.date),
                                y: .value("CPU P99", pt.cpuP99),
                                series: .value("Series", "P99-\(segment.offset)")
                            )
                            .foregroundStyle(StatusTone.warning.textColor)
                            .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.thick, lineCap: .round, lineJoin: .round, dash: [4, 3]))
                            .interpolationMethod(.linear)
                        }
                    }
                }

                if let selected = selectedCpuPoint {
                    RuleMark(x: .value("Time", selected.date))
                        .foregroundStyle(themeAccent.opacity(DesignTokens.Opacity.secondary))
                        .lineStyle(StrokeStyle(lineWidth: DesignTokens.Stroke.medium, dash: [4, 3]))

                    PointMark(
                        x: .value("Time", selected.date),
                        y: .value("CPU P50", selected.cpuP50)
                    )
                    .symbol {
                        Circle()
                            .fill(Color.white)
                            .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                            .overlay(Circle().stroke(themeAccent, lineWidth: DesignTokens.Stroke.thick))
                            .shadow(color: themeAccent, radius: DesignTokens.Shadow.smallRadius)
                    }
                }
            }
            .id("pages_cpu_\(viewModel.loadedDays)")
            .frame(height: DesignTokens.Layout.chartHeight)
            .accessibilityLabel(Text("CPU Execution Time"))
            .accessibilityValue(Text("\(viewModel.avgCpuP50.formatted(.number.precision(.fractionLength(2)))) ms"))
            .chartPlotStyle { plot in
                plot.clipped()
            }
            .chartYScale(domain: 0 ... yUpper)
            .chartXScale(domain: chartXRange)
            .transaction { $0.animation = nil }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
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
                    AxisGridLine(stroke: StrokeStyle(lineWidth: DesignTokens.Stroke.hairline, dash: [4]))
                        .foregroundStyle(Color.secondary.opacity(DesignTokens.Opacity.muted))
                    if let ms = value.as(Double.self) {
                        AxisValueLabel {
                            Text("\(ms.formatted(.number.precision(.fractionLength(1)))) ms")
                                .font(DesignTokens.Typography.caption2.weight(DesignTokens.Weight.medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: DesignTokens.Touch.minimum, alignment: .trailing)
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
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    let origin = geo[proxy.plotAreaFrame].origin
                                    let locationX = value.location.x - origin.x
                                    guard locationX >= 0, locationX <= proxy.plotAreaSize.width else { return }

                                    if let date: Date = proxy.value(atX: locationX) {
                                        let sampled = viewModel.dataPoints.filter { $0.requests > 0 && $0.cpuP50 > 0 }
                                        if let closest = findClosestWorkerPoint(for: date, in: sampled) {
                                            if selectedCpuPoint?.id != closest.id {
                                                HapticManager.impact(.light)
                                                selectedCpuPoint = closest
                                            }
                                        }
                                    }
                                }
                                .onEnded { _ in
                                    selectedCpuPoint = nil
                                }
                        )
                }
            }
        }
        .padding(DesignTokens.Spacing.cardPadding)
        .adaptiveCardSurface()
    }
}
