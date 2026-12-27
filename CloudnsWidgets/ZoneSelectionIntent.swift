import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Domain picker for the zone widget (iOS 17.2+)

//
// Why this is a separate widget kind (2026-12-25 investigation of the grey skeleton in ecbd894):
// - The CI package of ecbd894 did contain `CloudnsWidgets.appex/Metadata.appintents` (checked in the
//   artifact of run 51784768775), so missing App Intents metadata in the CI package is ruled out.
// - That metadata declared `SelectZoneIntent` as introduced in iOS 17.2, while the code offered the
//   intent widget from iOS 17.0. This widget is now offered only where the metadata says it exists.
// - ecbd894 also turned the existing `ZoneOverviewWidget` kind from a static into an intent
//   configuration, so widgets already on the Home Screen changed configuration type under them.
//   Here the static widget keeps its kind and behaviour, and the picker is a new, separate kind.
// Neither cause could be confirmed on the device that showed the skeleton; see the PR description.

/// One domain the picker offers (only domains the app saved a snapshot for).
@available(iOS 17.2, *)
struct ZoneWidgetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Domain"
    static let defaultQuery = ZoneWidgetEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

/// Reads the app's saved choices from the App Group, bounded by `BoundedWait.limit`.
/// Nothing is fetched from the network and the Keychain is never read.
@available(iOS 17.2, *)
struct ZoneWidgetEntityQuery: EntityQuery {
    func entities(for identifiers: [ZoneWidgetEntity.ID]) async throws -> [ZoneWidgetEntity] {
        // Only real domains resolve; a ticked notice row resolves to nothing, so the widget follows the
        // domain opened last instead of keeping the notice selected.
        await Self.rows().filter { identifiers.contains($0.id) && WidgetIdentifier.isUsable($0.id) }
    }

    func suggestedEntities() async throws -> [ZoneWidgetEntity] {
        await Self.rows()
    }

    private static func rows() async -> [ZoneWidgetEntity] {
        let fallback = [ZoneWidgetEntity(id: WidgetNotice.openAppFirst.rawValue, name: WidgetNotice.openAppFirst.title)]
        return await BoundedWait.run(fallback: fallback) {
            let store = WidgetDataStore.shared
            return WidgetZoneChoices.pickerRows(isSharingAvailable: store.isSharedContainerAvailable, choices: store.zoneChoices())
                .map { ZoneWidgetEntity(id: $0.id, name: $0.name) }
        }
    }
}

@available(iOS 17.2, *)
struct SelectZoneIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Domain"
    static let description = IntentDescription("Choose the domain this widget shows. Leave empty to follow the domain you opened last.")

    @Parameter(title: "Domain")
    var zone: ZoneWidgetEntity?

    init() {}
}

/// Timeline for the picker widget. Every read is local and synchronous; nothing here can wait forever.
@available(iOS 17.2, *)
struct ZoneIntentTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ZoneWidgetEntry {
        ZoneWidgetEntry(date: Date(), snapshot: .preview())
    }

    func snapshot(for configuration: SelectZoneIntent, in context: Context) async -> ZoneWidgetEntry {
        if context.isPreview {
            return ZoneWidgetEntry(date: Date(), snapshot: .preview())
        }
        let entry = ZoneEntryResolver.entry(choiceId: configuration.zone?.id, store: WidgetDataStore.shared)
        WidgetDataStore.shared.record(.snapshot, outcome: entry.outcome)
        return entry
    }

    func timeline(for configuration: SelectZoneIntent, in context: Context) async -> Timeline<ZoneWidgetEntry> {
        let entry = ZoneEntryResolver.entry(choiceId: configuration.zone?.id, store: WidgetDataStore.shared)
        WidgetDataStore.shared.record(.timeline, outcome: entry.outcome)
        return WidgetFreshness.timeline(hasNotice: entry.notice != nil) { date in
            ZoneWidgetEntry(date: date, snapshot: entry.snapshot, notice: entry.notice)
        }
    }
}

@available(iOS 17.2, *)
struct ZonePickerWidget: Widget {
    /// A kind of its own: the static `ZoneOverviewWidget` already on Home Screens is left untouched.
    let kind = "ZoneOverviewPickerWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectZoneIntent.self, provider: ZoneIntentTimelineProvider()) { entry in
            ZoneOverviewEntryView(entry: entry)
        }
        .configurationDisplayName("Domain Analytics (Choose Domain)")
        .description("Pick one of your favourite or recently opened domains. Shows data the app saved; no network access.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

// MARK: - Bounded wait

/// Runs a local read with a time limit, so the picker never keeps showing "Loading…".
enum BoundedWait {
    static let limit: TimeInterval = 2

    static func run<T: Sendable>(seconds: TimeInterval = limit, fallback: T, _ operation: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { (continuation: CheckedContinuation<T, Never>) in
            let gate = ResumeOnce(continuation)
            Task.detached { gate.resume(with: operation()) }
            Task.detached {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                gate.resume(with: fallback)
            }
        }
    }
}

/// Resumes a continuation exactly once, whichever caller comes first.
private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(with value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
