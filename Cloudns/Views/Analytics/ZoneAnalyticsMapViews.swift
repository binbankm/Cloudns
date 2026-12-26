import MapKit
import SwiftUI

// MARK: - MapAnnotationItem & PulsingAnnotationView

struct MapAnnotationItem: Identifiable, Sendable {
    /// Stable per country; a fresh UUID on every recompute churned map annotations.
    var id: String { countryCode }
    let countryCode: String
    let coordinate: CLLocationCoordinate2D
    let size: CGFloat
    let requests: Int
    let ratio: Double

    init(
        countryCode: String,
        coordinate: CLLocationCoordinate2D,
        size: CGFloat = 12.0,
        requests: Int,
        ratio: Double
    ) {
        self.countryCode = countryCode
        self.coordinate = coordinate
        self.size = size
        self.requests = requests
        self.ratio = ratio
    }
}

struct PulsingAnnotationView: View {
    let item: MapAnnotationItem
    let isSelected: Bool
    @State private var isPulsing = false

    init(item: MapAnnotationItem, isSelected: Bool) {
        self.item = item
        self.isSelected = isSelected
    }

    private var heatColor: Color {
        switch item.ratio {
        case 0.7...: return .red
        case 0.3 ..< 0.7: return .orange
        case 0.1 ..< 0.3: return .yellow
        default: return .cyan
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(heatColor, lineWidth: 2)
                .frame(width: item.size, height: item.size)
                .scaleEffect(isPulsing ? 2.5 : 1.0)
                .opacity(isPulsing ? 0.0 : 0.8)

            Circle()
                .fill(heatColor)
                .frame(width: item.size, height: item.size)
                .overlay(Circle().stroke(Color.white, lineWidth: isSelected ? 2.5 : 0.5))
                .shadow(color: heatColor.opacity(0.6), radius: isSelected ? 10 : 3, x: 0, y: 0)
                .scaleEffect(isSelected ? 1.3 : 1.0)
        }
        .onAppear {
            withAnimation(Animation.easeOut(duration: 2.0).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
    }
}

extension ZoneAnalyticsView {
    var insightsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            analyticsCardTitle("Edge Caching Savings", icon: AppSymbol.cache)

            LabeledContent {
                Text(verbatim: ByteCountFormatters.format(viewModel.totalCachedBandwidthBytes))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            } label: {
                Text("Origin Bandwidth Saved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            LabeledContent {
                Text(viewModel.cachedRatio, format: .percent.precision(.fractionLength(1)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(viewModel.cachedRatio > 0.5 ? StatusTone.success.textColor : StatusTone.warning.textColor)
            } label: {
                Text("Edge Cache Ratio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .adaptiveCardSurface()
    }

    // MARK: - Helpers

    func dateFromString(_ dateString: String) -> Date {
        DateFormatters.parseChartDate(dateString)
    }

    func formattedPointDate(_ point: AnalyticsDataPoint) -> String {
        let date = dateFromString(point.dimensions.datetime ?? point.dimensions.date ?? "")
        return DateFormatters.formatChartDetailDate(date, isHourly: isHourlyData)
    }

    func findClosestPoint(for date: Date, in points: [AnalyticsDataPoint]) -> AnalyticsDataPoint? {
        guard !points.isEmpty else { return nil }
        return points.min(by: {
            let d1 = abs(dateFromString($0.dimensions.datetime ?? $0.dimensions.date ?? "").timeIntervalSince(date))
            let d2 = abs(dateFromString($1.dimensions.datetime ?? $1.dimensions.date ?? "").timeIntervalSince(date))
            return d1 < d2
        })
    }
}
