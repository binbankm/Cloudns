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
        size: CGFloat = DesignTokens.Layout.mapMarker,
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(item: MapAnnotationItem, isSelected: Bool) {
        self.item = item
        self.isSelected = isSelected
    }

    /// Traffic share reads as theme-color intensity: hotter origins are more opaque.
    private var heatColor: Color {
        switch item.ratio {
        case 0.7...: return themeAccent
        case 0.3 ..< 0.7: return themeAccent.opacity(DesignTokens.Opacity.prominent)
        case 0.1 ..< 0.3: return themeAccent.opacity(DesignTokens.Opacity.secondary)
        default: return themeAccent.opacity(DesignTokens.Opacity.disabled)
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(heatColor, lineWidth: DesignTokens.Stroke.thick)
                .frame(width: item.size, height: item.size)
                .scaleEffect(isPulsing ? 2.5 : DesignTokens.Opacity.opaque)
                .opacity(isPulsing ? DesignTokens.Opacity.hidden : DesignTokens.Opacity.nearOpaque)

            Circle()
                .fill(heatColor)
                .frame(width: item.size, height: item.size)
                .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: isSelected ? DesignTokens.Stroke.chart : DesignTokens.Stroke.hairline))
                .shadow(color: heatColor.opacity(DesignTokens.Opacity.secondary),
                        radius: isSelected ? DesignTokens.Shadow.cardRadius : DesignTokens.Shadow.smallRadius, x: 0, y: DesignTokens.Spacing.none)
                .scaleEffect(isSelected ? 1.3 : 1.0)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(Animation.easeOut(duration: DesignTokens.Motion.pulseDuration).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
    }
}

extension ZoneAnalyticsView {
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
