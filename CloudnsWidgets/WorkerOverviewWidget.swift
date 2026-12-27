import SwiftUI
import WidgetKit

// MARK: - Worker Timeline Provider

public struct WorkerTimelineProvider: TimelineProvider {
    public typealias Entry = WorkerWidgetEntry

    public init() {}

    public func placeholder(in context: Context) -> WorkerWidgetEntry {
        WorkerWidgetEntry(date: Date(), snapshot: .preview())
    }

    public func getSnapshot(in context: Context, completion: @escaping (WorkerWidgetEntry) -> Void) {
        completion(Self.entry(isPreview: context.isPreview))
    }

    /// Gallery: sample data. Placed widget: the app's last saved Worker, or a notice when there is none.
    static func entry(isPreview: Bool) -> WorkerWidgetEntry {
        let store = WidgetDataStore.shared
        let stored = isPreview ? nil : store.workerSnapshot()
        let notice = WidgetNotice.forWidget(
            isPreview: isPreview,
            isSharingAvailable: store.isSharedContainerAvailable,
            hasData: stored != nil
        )
        let sample = isPreview ? WorkerWidgetSnapshot.preview() : WorkerWidgetSnapshot.placeholder
        return WorkerWidgetEntry(date: Date(), snapshot: stored ?? sample, notice: notice)
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<WorkerWidgetEntry>) -> Void) {
        WidgetDataStore.shared.recordWidgetRun()
        let entry = Self.entry(isPreview: false)
        completion(WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            WorkerWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        })
    }
}

// MARK: - Worker Widget Entry

public struct WorkerWidgetEntry: TimelineEntry {
    public let date: Date
    public let snapshot: WorkerWidgetSnapshot
    let notice: WidgetNotice?

    public init(date: Date, snapshot: WorkerWidgetSnapshot) {
        self.init(date: date, snapshot: snapshot, notice: nil)
    }

    init(date: Date, snapshot: WorkerWidgetSnapshot, notice: WidgetNotice?) {
        self.date = date
        self.snapshot = snapshot
        self.notice = notice
    }
}

// MARK: - Worker Widget Definition

public struct WorkerOverviewWidget: Widget {
    public let kind: String = "WorkerOverviewWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WorkerTimelineProvider()) { entry in
            WorkerOverviewEntryView(entry: entry)
        }
        .configurationDisplayName(LocalizedStringResource("Worker Overview", comment: "Worker Widget Display Name"))
        .description(LocalizedStringResource(
            "Monitor real-time requests, success rate, and CPU time for your Cloudflare Worker.",
            comment: "Worker Widget Description"
        ))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Entry View

struct WorkerOverviewEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: WorkerWidgetEntry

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
                WorkerSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            case .systemMedium:
                WorkerMediumWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            default:
                WorkerSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            }
        }
        .widgetURL(WidgetLink.worker(entry.snapshot.id))
    }
}
