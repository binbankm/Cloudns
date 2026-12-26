import SwiftUI

// MARK: - DashboardStatusRow

/// The dashboard's one-row card for a section that has nothing to list right now: all good,
/// loading, failed to load, or empty. Every section collapses to this same shape — standard
/// `IconListRow`, card padding, optional trailing control (spinner, "Try Again", "Add Domain") —
/// so the collapsed sections line up with the expanded cards around them instead of each
/// hand-drawing its own row.
struct DashboardStatusRow<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    let systemImage: String
    var tone: StatusTone?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            IconListRow(title: title, subtitle: subtitle, systemImage: systemImage, tone: tone)
            trailing()
        }
        .padding(.horizontal, LayoutSpacing.cardPadding)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget, alignment: .leading)
        .adaptiveCardSurface()
    }
}

extension DashboardStatusRow where Trailing == EmptyView {
    init(title: Text, subtitle: Text? = nil, systemImage: String, tone: StatusTone? = nil) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage, tone: tone) {
            EmptyView()
        }
    }
}
