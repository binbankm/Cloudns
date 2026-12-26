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
    @Environment(\.themeAccent) private var themeAccent

    init(item: MapAnnotationItem, isSelected: Bool) {
        self.item = item
        self.isSelected = isSelected
    }

    /// Traffic share reads as theme-color intensity: hotter origins are more opaque.
    private var heatColor: Color {
        switch item.ratio {
        case 0.7...: return themeAccent
        case 0.3 ..< 0.7: return themeAccent.opacity(0.75)
        case 0.1 ..< 0.3: return themeAccent.opacity(0.55)
        default: return themeAccent.opacity(0.4)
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
        VStack(alignment: .leading, spacing: LayoutSpacing.cardPadding) {
            analyticsCardTitle("Edge Caching Savings", icon: AppSymbol.cache)

            LabeledContent {
                Text(verbatim: ByteCountFormatters.format(viewModel.totalCachedBandwidthBytes))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .displayValue()
            } label: {
                FeatureRowLabel(title: "Origin Bandwidth Saved", icon: AppSymbol.upDown)
            }

            Divider()

            LabeledContent {
                Text(viewModel.cachedRatio, format: .percent.precision(.fractionLength(1)))
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(viewModel.cachedRatio > 0.5 ? StatusTone.success.textColor : StatusTone.warning.textColor)
            } label: {
                FeatureRowLabel(title: "Edge Cache Ratio", icon: AppSymbol.cache)
            }
        }
        .padding(LayoutSpacing.cardPadding)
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
