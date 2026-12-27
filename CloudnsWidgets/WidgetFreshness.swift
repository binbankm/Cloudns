import SwiftUI
import WidgetKit

// MARK: - Widget data freshness

/// How old the shown numbers are. Widgets only show what the app last synced, so every data widget
/// shows the age and greys out data older than `staleAfter`.
enum WidgetFreshness {
    /// Data older than this is shown greyed out with a warning-coloured "Updated …" label.
    static let staleAfter: TimeInterval = 60 * 60

    /// Spacing of timeline entries. The app pushes new data with a reload whenever it syncs; the entries
    /// only keep the label moving. WidgetKit budgets reloads, so never ask for less than 15 minutes.
    static let reloadInterval: TimeInterval = 15 * 60

    /// Entries cover a bit more than an hour, so the label turns grey on time even if a reload is late.
    static let entryCount = 6

    /// `false` for a zone that was listed but never opened (no analytics saved yet).
    static func hasData(_ lastUpdated: Date) -> Bool {
        lastUpdated > .distantPast
    }

    static func isStale(_ lastUpdated: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastUpdated) > staleAfter
    }

    /// "Updated 5 min ago"-style text in the widget's language.
    static func text(_ lastUpdated: Date, now: Date, locale: Locale) -> Text {
        if now.timeIntervalSince(lastUpdated) < 60 {
            return Text("Updated just now", bundle: .widgetResources)
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .short
        let relative = formatter.localizedString(for: lastUpdated, relativeTo: now)
        return Text("Updated \(relative)", bundle: .widgetResources)
    }

    /// Shortest age for the Lock Screen, e.g. "5m" / "5分钟", in the widget's language.
    static func compactAge(_ lastUpdated: Date, now: Date, locale: Locale) -> String {
        let seconds = max(0, now.timeIntervalSince(lastUpdated))
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = seconds < 3600 ? [.minute] : (seconds < 86400 ? [.hour] : [.day])
        return formatter.string(from: max(seconds, 60)) ?? ""
    }

    /// One entry per `reloadInterval` when there is data to age; a single entry for a notice.
    static func timeline<Entry: TimelineEntry>(now: Date = Date(), hasNotice: Bool, entry: (Date) -> Entry) -> Timeline<Entry> {
        let count = hasNotice ? 1 : entryCount
        let entries = (0 ..< count).map { entry(now.addingTimeInterval(Double($0) * reloadInterval)) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(reloadInterval)))
    }
}

/// What a data widget shows, so its "no data yet" hint names the right place to open in the app.
enum WidgetDataKind {
    case zone
    case worker
    case pages
    case status
    case attention

    /// Shown instead of the age when the app has not synced this widget's data yet.
    var emptyHint: LocalizedStringKey {
        switch self {
        case .zone: return "Open the domain in Cloudns to load data"
        case .worker: return "Open the Worker in Cloudns to load data"
        case .pages: return "Open the Pages project in Cloudns to load data"
        case .status: return "Open Cloudns to load Cloudflare status"
        case .attention: return "Open the Cloudns dashboard to load data"
        }
    }
}

/// One-line "Updated 5 min ago" footer shared by every data widget; warning-coloured once stale.
struct WidgetFreshnessLabel: View {
    @Environment(\.locale) private var locale
    let lastUpdated: Date
    /// The timeline entry's date (never `Date()` in a view, so snapshots and timelines stay exact).
    let now: Date
    /// Picks the "no data yet" hint.
    let kind: WidgetDataKind

    var body: some View {
        Group {
            if WidgetFreshness.hasData(lastUpdated) {
                let stale = WidgetFreshness.isStale(lastUpdated, now: now)
                Label {
                    WidgetFreshness.text(lastUpdated, now: now, locale: locale)
                } icon: {
                    Image(systemName: stale ? AppSymbol.certificateExpiring : AppSymbol.clock)
                }
                .foregroundStyle(stale ? WidgetStatusColor.warning.color : Color.secondary)
            } else {
                Text(kind.emptyHint, bundle: .widgetResources)
                    .foregroundStyle(.secondary)
            }
        }
        .font(DesignTokens.Typography.caption2)
        .lineLimit(1)
        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
    }
}

extension View {
    /// Greys out widget content whose data is missing or older than `WidgetFreshness.staleAfter`.
    @ViewBuilder
    func dimmedWhenStale(_ lastUpdated: Date, now: Date) -> some View {
        if !WidgetFreshness.hasData(lastUpdated) || WidgetFreshness.isStale(lastUpdated, now: now) {
            self.saturation(0).opacity(DesignTokens.Opacity.secondary)
        } else {
            self
        }
    }
}
