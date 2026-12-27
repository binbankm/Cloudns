import SwiftUI
import WidgetKit

// MARK: - Pages Timeline Provider

public struct PagesTimelineProvider: TimelineProvider {
    public typealias Entry = PagesWidgetEntry

    public init() {}

    public func placeholder(in context: Context) -> PagesWidgetEntry {
        PagesWidgetEntry(date: Date(), snapshot: .preview())
    }

    public func getSnapshot(in context: Context, completion: @escaping (PagesWidgetEntry) -> Void) {
        completion(Self.entry(isPreview: context.isPreview))
    }

    /// Gallery: sample data. Placed widget: the app's last saved project, or a notice when there is none.
    static func entry(isPreview: Bool) -> PagesWidgetEntry {
        let store = WidgetDataStore.shared
        let stored = isPreview ? nil : store.pagesSnapshot()
        let notice = WidgetNotice.forWidget(
            isPreview: isPreview,
            isSharingAvailable: store.isSharedContainerAvailable,
            hasData: stored != nil
        )
        let sample = isPreview ? PagesWidgetSnapshot.preview() : PagesWidgetSnapshot.placeholder
        return PagesWidgetEntry(date: Date(), snapshot: stored ?? sample, notice: notice)
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<PagesWidgetEntry>) -> Void) {
        WidgetDataStore.shared.recordWidgetRun()
        let entry = Self.entry(isPreview: false)
        completion(WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            PagesWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        })
    }
}

// MARK: - Pages Widget Entry

public struct PagesWidgetEntry: TimelineEntry {
    public let date: Date
    public let snapshot: PagesWidgetSnapshot
    let notice: WidgetNotice?

    public init(date: Date, snapshot: PagesWidgetSnapshot) {
        self.init(date: date, snapshot: snapshot, notice: nil)
    }

    init(date: Date, snapshot: PagesWidgetSnapshot, notice: WidgetNotice?) {
        self.date = date
        self.snapshot = snapshot
        self.notice = notice
    }
}

// MARK: - Pages Widget Definition

public struct PagesOverviewWidget: Widget {
    public let kind: String = "PagesOverviewWidget"

    public init() {}

    public var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PagesTimelineProvider()) { entry in
            PagesOverviewEntryView(entry: entry)
        }
        .configurationDisplayName(LocalizedStringResource("Pages Overview", comment: "Pages Widget Display Name"))
        .description(LocalizedStringResource(
            "Monitor deployment status, production branch, and traffic for your Cloudflare Pages project.",
            comment: "Pages Widget Description"
        ))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Entry View

struct PagesOverviewEntryView: View {
    @Environment(\.widgetFamily) var family
    let entry: PagesWidgetEntry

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
                PagesSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            case .systemMedium:
                PagesMediumWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            default:
                PagesSmallWidgetView(snapshot: entry.snapshot, referenceDate: entry.date)
                    .widgetBackground()
            }
        }
        .widgetURL(WidgetLink.pages(entry.snapshot.id))
    }
}
