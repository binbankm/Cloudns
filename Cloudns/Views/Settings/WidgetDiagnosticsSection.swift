import SwiftUI

// MARK: - Widget diagnostics

/// What each half of the App Group sharing sees, so a screenshot of this section tells why a widget
/// stays empty. "App side" only proves the app can open its container; the widget rows show whether
/// the widget ever wrote into that same container and what it showed last. No email or key appears here.
struct WidgetDiagnosticsSection: View {
    let report: WidgetSharingReport

    var body: some View {
        Section {
            // One glyph per fact: four rows used to share the generic info icon, so the
            // section could only be scanned by reading every title.
            row(icon: AppSymbol.sync, title: "App-Side Data Sharing") {
                if report.isAppSideAvailable {
                    CapsuleBadge("Available", tone: .success, systemImage: StatusTone.success.symbol)
                } else {
                    CapsuleBadge("Unavailable", tone: .warning, systemImage: StatusTone.warning.symbol)
                }
            }
            row(icon: AppSymbol.configuration, title: "App Group in Use") {
                groupValue(report.appGroup)
            }
            row(icon: AppSymbol.members, title: "Widget Profile Groups") {
                if report.widgetProfileGroups.isEmpty {
                    Text("Not Found").displayValue()
                } else {
                    Text(verbatim: report.widgetProfileGroups.joined(separator: "\n")).displayValue()
                }
            }
            row(icon: AppSymbol.verified, title: "Profiles Match") {
                profileMatchValue
            }
            row(icon: AppSymbol.appBadge, title: "Widget's App Group") {
                groupValue(report.widgetGroup)
            }
            row(icon: AppSymbol.clock, title: "Widget Last Read") {
                if let activity = report.widgetLastActivity {
                    Text(verbatim: Self.relativeTime(activity)).displayValue()
                } else {
                    Text("Never in This Container").displayValue()
                }
            }
            row(icon: AppSymbol.widgets, title: "Widget Showed") {
                outcomeValue
            }
            row(icon: AppSymbol.domain, title: "Domains Shared with Widget") {
                Text(verbatim: "\(report.sharedZoneCount)").displayValue()
            }
            row(icon: AppSymbol.domain, title: "Domains the Widget Saw") {
                if let count = report.widgetZoneCount {
                    Text(verbatim: "\(count)").displayValue()
                } else {
                    Text(verbatim: "–").displayValue()
                }
            }
        } header: {
            Text("Widget Diagnostics")
        } footer: {
            FeatureFooter(text: report.footer)
        }
    }

    @ViewBuilder
    private var profileMatchValue: some View {
        switch report.profileMatch {
        case .shared:
            CapsuleBadge("Same Group", tone: .success, systemImage: StatusTone.success.symbol)
        case .mismatch:
            CapsuleBadge("Different Groups", tone: .warning, systemImage: StatusTone.warning.symbol)
        case .peerMissing:
            CapsuleBadge("One Profile Missing", tone: .warning, systemImage: StatusTone.warning.symbol)
        case .noProfiles:
            Text("No Profiles to Compare").displayValue()
        }
    }

    @ViewBuilder
    private var outcomeValue: some View {
        if let outcome = report.widgetOutcome {
            if let notice = outcome.notice {
                Text(verbatim: notice.title).displayValue()
            } else if let updated = outcome.dataUpdated, updated > .distantPast {
                Text("Data from \(Self.relativeTime(updated))").displayValue()
            } else {
                Text("Domain Without Data Yet").displayValue()
            }
        } else {
            Text(verbatim: "–").displayValue()
        }
    }

    private func row(icon: String, title: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        LabeledContent {
            // No outer colour here: text values carry displayValue(), badges keep their tone.
            value()
                .font(.subheadline)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        } label: {
            // No settings-<symbol> identifier: several rows share an icon, and duplicate
            // identifiers would make UI tests and the screenshot crawler ambiguous.
            FeatureRowLabel(title: title, icon: icon)
        }
    }

    @ViewBuilder
    private func groupValue(_ group: String?) -> some View {
        if let group {
            // Group identifiers are technical values: monospaced, like every other ID.
            Text(verbatim: group)
                .font(.caption.monospaced())
                .displayValue()
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        } else {
            Text("None").displayValue()
        }
    }

    private static func relativeTime(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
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
