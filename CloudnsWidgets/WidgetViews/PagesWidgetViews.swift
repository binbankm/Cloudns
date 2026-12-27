import SwiftUI
import WidgetKit

// MARK: - Pages Small Widget View

public struct PagesSmallWidgetView: View {
    let snapshot: PagesWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: PagesWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            WidgetSmallHeader(
                icon: AppSymbol.fileImage,
                name: snapshot.name,
                dotColor: PagesBuildState(snapshot.latestStatus).color
            )
            WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .pages)

            VStack(spacing: DesignTokens.Spacing.none) {
                PagesMetricRows(snapshot: snapshot, longTitles: false)
            }
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.pages(snapshot.id))
    }
}

// MARK: - Pages Medium Widget View

public struct PagesMediumWidgetView: View {
    let snapshot: PagesWidgetSnapshot

    /// The timeline entry's date, used to show how old the data is.
    let referenceDate: Date

    public init(snapshot: PagesWidgetSnapshot, referenceDate: Date) {
        self.snapshot = snapshot
        self.referenceDate = referenceDate
    }

    public var body: some View {
        HStack(spacing: DesignTokens.Spacing.lg) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                WidgetMediumHeader(
                    icon: AppSymbol.fileImage,
                    name: snapshot.name,
                    subtitle: snapshot.subdomain.map { Text(verbatim: $0) }
                )
                Spacer(minLength: DesignTokens.Spacing.none)
                WidgetFreshnessLabel(lastUpdated: snapshot.lastUpdated, now: referenceDate, kind: .pages)
                WidgetStatusLine(
                    status: Text("Production", bundle: .widgetResources),
                    dotColor: PagesBuildState(snapshot.latestStatus).color,
                    badge: snapshot.productionBranch.map { WidgetBadge(title: Text(verbatim: $0), icon: AppSymbol.routing) }
                )
            }
            .frame(width: WidgetMediumLayout.identityWidth, alignment: .leading)

            Divider()

            VStack(spacing: DesignTokens.Spacing.none) {
                PagesMetricRows(snapshot: snapshot, longTitles: true)
            }
            .frame(maxWidth: .infinity)
            .dimmedWhenStale(snapshot.lastUpdated, now: referenceDate)
        }
        .widgetContentPadding(DesignTokens.Spacing.lg)
        .widgetTextSizeLimit()
        .widgetURL(WidgetLink.pages(snapshot.id))
    }
}

// MARK: - Shared rows

private struct PagesMetricRows: View {
    let snapshot: PagesWidgetSnapshot
    let longTitles: Bool

    var body: some View {
        WidgetMetricRow(title: longTitles ? "24h Requests" : "Requests", value: snapshot.formattedRequests, icon: AppSymbol.consume)
        WidgetMetricRow(
            title: longTitles ? "Build Status" : "Status",
            localizedValue: PagesBuildState(snapshot.latestStatus).title,
            icon: AppSymbol.certificate,
            tint: PagesBuildState(snapshot.latestStatus).color
        )
        WidgetMetricRow(title: longTitles ? "Prod Branch" : "Branch", value: snapshot.formattedBranch, icon: AppSymbol.routing, valueIsName: true)
        WidgetMetricRow(
            title: longTitles ? "24h Errors" : "Errors",
            value: snapshot.formattedErrors,
            icon: AppSymbol.warning,
            tint: (snapshot.errors24h ?? 0) > 0 ? WidgetStatusColor.error.color : .secondary
        )
    }
}

/// The latest deployment's stage status (Cloudflare `latest_stage.status`) as a word and a colour.
struct PagesBuildState {
    let title: LocalizedStringKey
    let color: Color

    init(_ status: String) {
        switch status.lowercased() {
        case "success": (title, color) = ("Success", WidgetStatusColor.success.color)
        case "failure", "failed": (title, color) = ("Failed", WidgetStatusColor.error.color)
        case "active": (title, color) = ("In Progress", WidgetStatusColor.warning.color)
        case "idle": (title, color) = ("Queued", WidgetStatusColor.warning.color)
        case "canceled": (title, color) = ("Canceled", WidgetStatusColor.inactive.color)
        case "skipped": (title, color) = ("Skipped", WidgetStatusColor.inactive.color)
        default: (title, color) = ("Unknown", WidgetStatusColor.inactive.color)
        }
    }
}
