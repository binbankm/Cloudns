import SwiftUI

// MARK: - Widget sharing report

/// The widget diagnostics shown in Feedback & Diagnostics, built from what each half of the App Group
/// sharing saw.
/// "App side available" alone only proves the app opened a container; the widget's own record in that
/// container is what shows the two halves really share it.
struct WidgetSharingReport: Equatable {
    enum Hint: Equatable {
        case appSideUnavailable
        case profilesDiffer
        case widgetNeverWroteHere
        case noDomainsShared
        case widgetShowsNotice
        case allGood
    }

    let isAppSideAvailable: Bool
    let appGroup: String?
    let widgetProfileGroups: [String]
    let profileMatch: SharedAppGroup.ProfileMatch
    let widgetGroup: String?
    let widgetLastActivity: Date?
    let widgetZoneCount: Int?
    let sharedZoneCount: Int
    /// What the zone widget showed at its last refresh.
    let widgetOutcome: WidgetDiagnostics.Outcome?

    var hint: Hint {
        if !isAppSideAvailable { return .appSideUnavailable }
        if profileMatch == .mismatch || profileMatch == .peerMissing { return .profilesDiffer }
        if widgetLastActivity == nil { return .widgetNeverWroteHere }
        if sharedZoneCount == 0 { return .noDomainsShared }
        if widgetOutcome?.notice != nil { return .widgetShowsNotice }
        return .allGood
    }

    /// Whether Settings shows its one-line "widget needs attention" entry. A widget that never ran
    /// usually just means none is placed, so that alone doesn't count.
    var needsAttention: Bool {
        switch hint {
        case .appSideUnavailable, .profilesDiffer, .noDomainsShared, .widgetShowsNotice:
            return true
        case .widgetNeverWroteHere, .allGood:
            return false
        }
    }

    var footer: LocalizedStringKey {
        switch hint {
        case .appSideUnavailable:
            return "The signing tool didn't keep the App Group. Re-sign Cloudns with App Groups enabled."
        case .profilesDiffer:
            return """
            The app and the widget were signed with different App Groups, so the widget can't see the app's data. \
            Re-sign so both use the same App Group.
            """
        case .widgetNeverWroteHere:
            return """
            The widget hasn't read this container yet. Add or edit the widget, then check again. \
            If it still says Never, the widget is using a different container.
            """
        case .noDomainsShared:
            return "No domains are shared yet. Open the Dashboard once so the widget gets your domains."
        case .widgetShowsNotice:
            return "The widget is showing a notice instead of data. Open the Dashboard once, then check again."
        case .allGood:
            return "If a widget stays empty, open the Dashboard once, then remove the widget and add it again."
        }
    }

    static func make(
        isAppSideAvailable: Bool,
        appGroup: String?,
        ownProfileGroups: [String],
        widgetProfileGroups: [String],
        diagnostics: WidgetDiagnostics?,
        sharedZoneCount: Int
    ) -> WidgetSharingReport {
        WidgetSharingReport(
            isAppSideAvailable: isAppSideAvailable,
            appGroup: appGroup,
            widgetProfileGroups: widgetProfileGroups,
            profileMatch: SharedAppGroup.profileMatch(own: ownProfileGroups, peer: widgetProfileGroups, group: appGroup),
            widgetGroup: diagnostics?.group,
            widgetLastActivity: diagnostics?.lastActivity,
            widgetZoneCount: diagnostics?.zoneCount,
            sharedZoneCount: sharedZoneCount,
            widgetOutcome: diagnostics?.lastOutcome
        )
    }

    @MainActor
    static func current() -> WidgetSharingReport {
        let store = WidgetDataStore.shared
        return make(
            isAppSideAvailable: store.isSharedContainerAvailable,
            appGroup: store.sharedGroupIdentifier,
            ownProfileGroups: SharedAppGroup.ownProfileGroups,
            widgetProfileGroups: SharedAppGroup.peerProfileGroups,
            diagnostics: store.widgetDiagnostics,
            sharedZoneCount: store.sharedZoneCount
        )
    }
}

// MARK: - Copyable summary

extension WidgetSharingReport {
    /// Plain-text lines for "Copy Diagnostic Info" (group names only, no account data).
    var summaryLines: String {
        let outcome: String
        if let notice = widgetOutcome?.notice {
            outcome = notice.rawValue
        } else if let updated = widgetOutcome?.dataUpdated {
            outcome = "data@\(Int(updated.timeIntervalSince1970))"
        } else {
            outcome = "-"
        }
        return """
        Widget Sharing: app=\(isAppSideAvailable) group=\(appGroup ?? "-") widgetGroup=\(widgetGroup ?? "-")
        Widget Profile Groups: \(widgetProfileGroups.isEmpty ? "-" : widgetProfileGroups.joined(separator: ","))
        Widget Last Read: \(widgetLastActivity.map { "\(Int($0.timeIntervalSince1970))" } ?? "never") outcome=\(outcome)
        Widget Domains: shared=\(sharedZoneCount) seen=\(widgetZoneCount.map(String.init) ?? "-") hint=\(hint)
        """
    }
}
