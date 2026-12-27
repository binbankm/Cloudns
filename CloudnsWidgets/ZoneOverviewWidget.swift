import SwiftUI
import WidgetKit

// MARK: - Zone Timeline Provider

/// Reads only what the app saved in the shared container (no network, no Keychain), so every
/// completion is called right away and the system never has to keep showing the placeholder.
struct ZoneTimelineProvider: TimelineProvider {
    typealias Entry = ZoneWidgetEntry

    func placeholder(in context: Context) -> ZoneWidgetEntry {
        ZoneWidgetEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (ZoneWidgetEntry) -> Void) {
        if context.isPreview {
            completion(ZoneWidgetEntry(date: Date(), snapshot: .preview()))
            return
        }
        let store = WidgetDataStore.shared
        let entry = ZoneEntryResolver.entry(store: store)
        store.record(.snapshot, outcome: entry.outcome)
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZoneWidgetEntry>) -> Void) {
        let store = WidgetDataStore.shared
        let entry = ZoneEntryResolver.entry(store: store)
        store.record(.timeline, outcome: entry.outcome)
        completion(WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            ZoneWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        })
    }
}

// MARK: - Entry resolution

/// Decides what a zone widget shows: the chosen domain (picker widget), else the domain the app synced
/// last, else a notice saying why there is none. Sample numbers only ever appear in the widget gallery.
enum ZoneEntryResolver {
    static func entry(choiceId: String? = nil, store: WidgetDataStore, now: Date = Date()) -> ZoneWidgetEntry {
        let resolved = WidgetZoneChoices.resolve(
            choiceId: choiceId,
            isSharingAvailable: store.isSharedContainerAvailable,
            snapshot: { store.zoneSnapshot(id: $0) },
            latest: store.zoneSnapshot()
        )
        if let snapshot = resolved.snapshot {
            return ZoneWidgetEntry(date: now, snapshot: snapshot)
        }
        return ZoneWidgetEntry(date: now, notice: resolved.notice ?? .openAppFirst)
    }
}

// MARK: - Zone Widget Entry

struct ZoneWidgetEntry: TimelineEntry, Sendable {
    let date: Date
    let snapshot: ZoneWidgetSnapshot
    /// Set when there is nothing real to show; the widget then explains why instead of showing numbers.
    var notice: WidgetNotice?

    init(date: Date, snapshot: ZoneWidgetSnapshot, notice: WidgetNotice? = nil) {
        self.date = date
        self.snapshot = snapshot
        self.notice = notice
    }

    init(date: Date = Date(), notice: WidgetNotice) {
        self.init(date: date, snapshot: .placeholder, notice: notice)
    }

    /// What this entry shows, for the diagnostics the app displays.
    var outcome: WidgetDiagnostics.Outcome {
        WidgetDiagnostics.Outcome(notice: notice, dataUpdated: notice == nil ? snapshot.lastUpdated : nil)
    }
}

extension ZoneWidgetSnapshot {
    /// Sample data for the widget gallery and placeholders: a realistic, up-to-date example.
    static func preview(now: Date = Date()) -> ZoneWidgetSnapshot {
        ZoneWidgetSnapshot(
            id: "preview-zone",
            name: "example.com",
            status: "active",
            plan: "Free",
            requests24h: 124_500,
            bytes24h: 2_450_000_000,
            cachedRatio: 0.78,
            threats24h: 142,
            isProxied: true,
            lastUpdated: now
        )
    }
}

// MARK: - Zone Overview Widget

public struct ZoneOverviewWidget: Widget {
    public let kind: String = "ZoneOverviewWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ZoneTimelineProvider()) { entry in
            ZoneOverviewEntryView(entry: entry)
        }
        .configurationDisplayName("Domain Analytics (Auto)")
        .description("Shows the domain you opened last. For a fixed domain, add Domain Analytics (Choose Domain) instead.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryRectangular,
            .accessoryCircular
        ])
    }
}

// MARK: - Entry View

struct ZoneOverviewEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: ZoneWidgetEntry

    var body: some View {
        if let notice = entry.notice {
            WidgetNoticeView(notice: notice)
        } else {
            snapshotView
        }
    }

    private var snapshotView: some View {
        Group {
            switch family {
            case .systemSmall:
                ZoneSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            case .systemMedium:
                ZoneMediumWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            case .accessoryRectangular:
                ZoneAccessoryRectangularView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .accessoryWidgetBackground()
            case .accessoryCircular:
                ZoneAccessoryCircularView(snapshot: entry.snapshot)
                    .accessoryWidgetBackground()
            default:
                ZoneSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            }
        }
        .widgetURL(WidgetLink.zone(entry.snapshot.id))
    }
}

// MARK: - Widget Background Extension

extension View {
    /// Root of every Home Screen widget: the system background and the app's theme colour.
    func widgetBackground() -> some View {
        systemWidgetBackground().widgetThemed()
    }

    @ViewBuilder
    private func systemWidgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(for: .widget) {
                Color(.systemBackground)
            }
        } else {
            self.background(Color(.systemBackground))
        }
    }

    @ViewBuilder
    func accessoryWidgetBackground() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(.clear, for: .widget)
        } else {
            self
        }
    }
}
