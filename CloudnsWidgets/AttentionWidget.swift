import SwiftUI
import WidgetKit

// MARK: - Needs Attention Timeline Provider

/// Reads the dashboard's "Needs Attention" list the app shared. No network, no Keychain.
struct AttentionTimelineProvider: TimelineProvider {
    typealias Entry = AttentionWidgetEntry

    func placeholder(in context: Context) -> AttentionWidgetEntry {
        AttentionWidgetEntry(date: Date(), snapshot: .preview())
    }

    func getSnapshot(in context: Context, completion: @escaping (AttentionWidgetEntry) -> Void) {
        completion(Self.entry(isPreview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AttentionWidgetEntry>) -> Void) {
        WidgetDataStore.shared.recordWidgetRun()
        let entry = Self.entry(isPreview: false)
        completion(WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            AttentionWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        })
    }

    /// Gallery: sample data. Placed widget: the list the dashboard saved last, or a notice when there is none
    /// (never an invented "all clear").
    static func entry(isPreview: Bool) -> AttentionWidgetEntry {
        let store = WidgetDataStore.shared
        let stored = isPreview ? nil : store.attentionSnapshot()
        let notice = WidgetNotice.forWidget(
            isPreview: isPreview,
            isSharingAvailable: store.isSharedContainerAvailable,
            hasData: stored != nil
        )
        let sample = isPreview ? AttentionWidgetSnapshot.preview() : AttentionWidgetSnapshot.placeholder
        return AttentionWidgetEntry(date: Date(), snapshot: stored ?? sample, notice: notice)
    }
}

// MARK: - Needs Attention Widget Entry

struct AttentionWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: AttentionWidgetSnapshot
    var notice: WidgetNotice?
}

// MARK: - Needs Attention Widget Definition

/// The dashboard's "Needs Attention" card on the Home Screen: incidents, certificate problems,
/// failed deployments, pending or paused zones and Development Mode.
struct AttentionWidget: Widget {
    let kind = "AttentionWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AttentionTimelineProvider()) { entry in
            AttentionEntryView(entry: entry)
        }
        .configurationDisplayName(LocalizedStringResource("Needs Attention", comment: "Attention Widget Display Name"))
        .description(LocalizedStringResource(
            "Domains, deployments and certificates that need a look, from the dashboard.",
            comment: "Attention Widget Description"
        ))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Entry View

struct AttentionEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AttentionWidgetEntry

    var body: some View {
        if let notice = entry.notice {
            WidgetNoticeView(notice: notice)
        } else {
            AttentionWidgetView(snapshot: entry.snapshot, referenceDate: entry.date, visibleCount: family == .systemMedium ? 3 : 1)
                .widgetBackground()
                .widgetURL(WidgetLink.home)
        }
    }
}

// MARK: - Gallery sample

extension AttentionWidgetSnapshot {
    static func preview(now: Date = Date()) -> AttentionWidgetSnapshot {
        AttentionWidgetSnapshot(
            items: [
                Item(kind: AttentionKind.failedDeployment.rawValue, targetId: "preview-docs", title: "docs"),
                Item(kind: AttentionKind.pendingZone.rawValue, targetId: "preview-zone", title: "example.org"),
                Item(kind: AttentionKind.developmentMode.rawValue, targetId: "preview-dev", title: "example.com")
            ],
            totalCount: 3,
            lastUpdated: now
        )
    }
}
