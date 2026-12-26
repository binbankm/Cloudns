import SwiftUI

// MARK: - FeedbackView

struct FeedbackView: View {
    @ObservedObject private var accountManager = AccountManager.shared
    @Environment(\.openURL) private var openURL
    @State private var feedbackText = ""

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private var systemVersion: String {
        UIDevice.current.systemVersion
    }

    private var deviceModel: String {
        UIDevice.current.model
    }

    private var widgetReport: WidgetSharingReport {
        WidgetSharingReport.current()
    }

    private var diagnosticSummary: String {
        """
        --- Cloudns Diagnostics ---
        App Version: v\(appVersion) (\(buildNumber))
        OS: iOS \(systemVersion)
        Device: \(deviceModel)
        Active Account: \(accountManager.activeEmail)
        Timestamp: \(DateFormatters.formatLocalDiagnosticTimestamp())
        \(widgetReport.summaryLines)
        """
    }

    /// The GitHub issue the submit button opens, pre-filled with what the user typed
    /// plus diagnostics. The account email is left out: the issue is public, unlike
    /// the copied summary the user pastes wherever they choose.
    private var issueURL: URL? {
        var components = URLComponents(string: "https://github.com/binbankm/Cloudns/issues/new")
        let firstLine = feedbackText
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let title = firstLine.map { String($0.prefix(80)) } ?? "Cloudns Feedback"
        let diagnostics = """
        --- Cloudns Diagnostics ---
        App Version: v\(appVersion) (\(buildNumber))
        OS: iOS \(systemVersion)
        Device: \(deviceModel)
        Timestamp: \(DateFormatters.formatLocalDiagnosticTimestamp())
        \(widgetReport.summaryLines)
        """
        let body = feedbackText.isEmpty ? diagnostics : "\(feedbackText)\n\n\(diagnostics)"
        components?.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: body)
        ]
        return components?.url
    }

    var body: some View {
        List {
            Section(header: Text("Feedback & Issue Description")) {
                TextEditor(text: $feedbackText)
                    .font(.body)
                    .frame(minHeight: 120)
                    // TextEditor has no placeholder on iOS 16; overlay one that hides once typing starts.
                    .overlay(alignment: .topLeading) {
                        if feedbackText.isEmpty {
                            Text("Describe the problem or suggestion…")
                                .font(.body)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
            }

            Section {
                LabeledValueRow(title: "App Version", value: "v\(appVersion) (\(buildNumber))", isTechnical: true)
                LabeledValueRow(title: "iOS System", value: "iOS \(systemVersion)", isTechnical: true)
                LabeledValueRow(title: "Account", value: accountManager.activeEmail, isTechnical: true)
                LabeledValueRow(
                    title: "Local Time",
                    value: DateFormatters.formatLocalDiagnosticTimestamp(),
                    isTechnical: true
                )

                FeatureButtonRow(
                    title: "Copy Diagnostic Info",
                    icon: AppSymbol.copy,
                    trailing: { EmptyView() }
                ) {
                    copyToClipboard(diagnosticSummary, toast: "Diagnostic Summary Copied")
                }
            } header: {
                Text("Environment Diagnostics")
            } footer: {
                FeatureFooter(
                    text: "Diagnostics info helps developers identify and resolve technical issues faster."
                )
            }

            WidgetDiagnosticsSection(report: widgetReport)

            Section {
                Button {
                    HapticManager.impact(.light)
                    if let issueURL {
                        openURL(issueURL)
                    }
                } label: {
                    Label("Submit Issue on GitHub", systemImage: AppSymbol.debug)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: LayoutSpacing.minTapTarget - 8)
                }
                .accentProminentButton()
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Feedback & Support")
        .navigationBarTitleDisplayMode(.inline)
    }
}
