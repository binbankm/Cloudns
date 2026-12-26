import SwiftUI
import WidgetKit

// MARK: - Worker Small Widget View

public struct WorkerSmallWidgetView: View {
    let snapshot: WorkerWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: WorkerWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WidgetSmallHeader(icon: AppSymbol.workers, name: snapshot.name)
            WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .worker)

            VStack(spacing: 0) {
                WorkerMetricRows(snapshot: snapshot, longTitles: false)
            }
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(12)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.worker(snapshot.id))
    }
}

// MARK: - Worker Medium Widget View

public struct WorkerMediumWidgetView: View {
    let snapshot: WorkerWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: WorkerWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                WidgetMediumHeader(
                    icon: AppSymbol.workers,
                    name: snapshot.name,
                    subtitle: Text("Cloudflare Worker", bundle: .widgetResources)
                )
                Spacer(minLength: 0)
                WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .worker)
            }
            .frame(width: WidgetMediumLayout.identityWidth, alignment: .leading)

            Divider()

            VStack(spacing: 0) {
                WorkerMetricRows(snapshot: snapshot, longTitles: true)
            }
            .frame(maxWidth: .infinity)
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(12)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.worker(snapshot.id))
    }
}

// MARK: - Shared rows

private struct WorkerMetricRows: View {
    let snapshot: WorkerWidgetSnapshot
    let longTitles: Bool

    var body: some View {
        WidgetMetricRow(title: longTitles ? "24h Invocations" : "Requests", value: snapshot.formattedRequests, icon: AppSymbol.run)
        WidgetMetricRow(title: longTitles ? "Success Rate" : "Success", value: snapshot.formattedSuccessRate, icon: AppSymbol.success)
        WidgetMetricRow(title: longTitles ? "Avg CPU Time" : "CPU Time", value: snapshot.formattedCpuTime, icon: AppSymbol.stopwatch)
        WidgetMetricRow(
            title: longTitles ? "24h Errors" : "Errors",
            value: snapshot.formattedErrors,
            icon: AppSymbol.warning,
            tint: (snapshot.errors24h ?? 0) > 0 ? WidgetStatusColor.error.color : .secondary
        )
    }
}
