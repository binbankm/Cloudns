import SwiftUI
import WidgetKit

// MARK: - Status Timeline Provider

struct StatusTimelineProvider: TimelineProvider {
    typealias Entry = StatusWidgetEntry

    func placeholder(in context: Context) -> StatusWidgetEntry {
        StatusWidgetEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (StatusWidgetEntry) -> Void) {
        completion(Self.entry(isPreview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusWidgetEntry>) -> Void) {
        WidgetDataStore.shared.recordWidgetRun()
        let entry = Self.entry(isPreview: false)
        completion(WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            StatusWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        })
    }

    /// Gallery: sample data. Placed widget: the status the app fetched last, or a notice when there is none
    /// (never a made-up "All Systems Operational").
    static func entry(isPreview: Bool) -> StatusWidgetEntry {
        let store = WidgetDataStore.shared
        let stored = isPreview ? nil : store.statusSnapshot()
        let notice = WidgetNotice.forWidget(
            isPreview: isPreview,
            isSharingAvailable: store.isSharedContainerAvailable,
            hasData: stored != nil
        )
        let sample = isPreview ? CFStatusWidgetSnapshot.preview() : CFStatusWidgetSnapshot.placeholder
        return StatusWidgetEntry(date: Date(), snapshot: stored ?? sample, notice: notice)
    }
}

// MARK: - Status Widget Entry

struct StatusWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: CFStatusWidgetSnapshot
    var notice: WidgetNotice?

    init(date: Date, snapshot: CFStatusWidgetSnapshot, notice: WidgetNotice? = nil) {
        self.date = date
        self.snapshot = snapshot
        self.notice = notice
    }
}

// MARK: - System Status Widget

public struct SystemStatusWidget: Widget {
    public let kind: String = "SystemStatusWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StatusTimelineProvider()) { entry in
            StatusOverviewEntryView(entry: entry)
        }
        .configurationDisplayName("Cloudflare Status")
        .description("Track Cloudflare global edge network health and incident alerts.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .accessoryInline
        ])
    }
}

// MARK: - Entry View

struct StatusOverviewEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: StatusWidgetEntry

    var body: some View {
        if let notice = entry.notice {
            WidgetNoticeView(notice: notice)
        } else {
            snapshotView
        }
    }

    @ViewBuilder
    private var snapshotView: some View {
        switch family {
        case .systemSmall:
            StatusSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                .widgetBackground()
        case .systemMedium:
            StatusMediumWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                .widgetBackground()
        case .accessoryInline:
            StatusAccessoryInlineView(snapshot: entry.snapshot)
                .accessoryWidgetBackground()
        default:
            StatusSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                .widgetBackground()
        }
    }
}
