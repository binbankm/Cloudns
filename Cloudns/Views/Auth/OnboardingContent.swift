import SwiftUI

// MARK: - Onboarding content

/// One onboarding page: a tag, a one-line title, a two-line description and a preview card that shows
/// what the feature looks like in the app.
struct OnboardingPage: Identifiable {
    let id: Int
    let badge: LocalizedStringKey
    let title: LocalizedStringKey
    let description: LocalizedStringKey
    let preview: OnboardingPreview
}

/// The sample card drawn on an onboarding page. Values are demo data, never the user's account.
struct OnboardingPreview {
    let title: LocalizedStringKey
    var count: String?
    let rows: [OnboardingPreviewRow]
}

/// One row of an onboarding preview card.
struct OnboardingPreviewRow {
    /// What sits in the leading column: a DNS record type tag or an entry icon.
    enum Leading {
        case recordType(String)
        case icon(String)
    }

    /// What sits on the trailing edge: the proxy cloud of a DNS record, a value, or a chevron.
    enum Trailing {
        case proxied(Bool)
        case value(Text)
        case chevron
    }

    let leading: Leading
    let title: Text
    var detail: Text?
    let trailing: Trailing
}

extension OnboardingPage {
    /// The four onboarding pages. The last page shows the device's own biometry (Face ID or Touch ID).
    static func all(biometryIcon: String, biometryBadge: LocalizedStringKey) -> [OnboardingPage] {
        [
            OnboardingPage(
                id: 0,
                badge: "DNS & Edge Fleet",
                title: "Manage Every DNS Record in One Place",
                description: "Add and edit records or switch the proxy on and off. Changes go live across Cloudflare's edge network.",
                preview: OnboardingPreview(title: "DNS Records", count: "12", rows: [
                    OnboardingPreviewRow(leading: .recordType("A"), title: Text(verbatim: "example.com"),
                                         detail: Text(verbatim: "192.0.2.10"), trailing: .proxied(true)),
                    OnboardingPreviewRow(leading: .recordType("AAAA"), title: Text(verbatim: "www"),
                                         detail: Text(verbatim: "2001:db8::1"), trailing: .proxied(true)),
                    OnboardingPreviewRow(leading: .recordType("CNAME"), title: Text(verbatim: "blog"),
                                         detail: Text(verbatim: "example.pages.dev"), trailing: .proxied(true)),
                    OnboardingPreviewRow(leading: .recordType("MX"), title: Text(verbatim: "@"),
                                         detail: Text(verbatim: "mail.example.com"), trailing: .proxied(false))
                ])
            ),
            OnboardingPage(
                id: 1,
                badge: "Security & WAF",
                title: "Stop Attacks in Seconds",
                description: "Turn on Under Attack Mode and manage WAF rules. Features follow each zone's Cloudflare plan.",
                preview: OnboardingPreview(title: "Security", rows: [
                    OnboardingPreviewRow(leading: .icon(AppSymbol.securityAlert), title: Text("Under Attack Mode"),
                                         trailing: .value(Text("Off"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.shield), title: Text("Security Level"),
                                         trailing: .value(Text("Medium"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.waf), title: Text("WAF Custom Rules"),
                                         trailing: .value(Text(verbatim: "3"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.rateLimit), title: Text("Rate Limiting"),
                                         trailing: .value(Text("On")))
                ])
            ),
            OnboardingPage(
                id: 2,
                badge: "Quick Actions",
                title: "Act Fast, Wherever You Are",
                description: "Purge the cache or toggle Development Mode in one tap. Home Screen widgets show your zones at a glance.",
                preview: OnboardingPreview(title: "Widgets", rows: [
                    OnboardingPreviewRow(leading: .icon(AppSymbol.purge), title: Text("Purge Everything"), trailing: .chevron),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.developmentMode), title: Text("Development Mode"),
                                         trailing: .value(Text("Off"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.cache), title: Text("Cache Hit Ratio"),
                                         trailing: .value(Text(verbatim: "68%"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.workers), title: Text("Workers"),
                                         trailing: .chevron)
                ])
            ),
            OnboardingPage(
                id: 3,
                badge: biometryBadge,
                title: "Your Key Stays on This Device",
                description: "Your email and Global API Key are kept in the iOS Keychain. Turn on App Lock for extra protection.",
                preview: OnboardingPreview(title: "Security", rows: [
                    OnboardingPreviewRow(leading: .icon(AppSymbol.email), title: Text("Account Email"),
                                         detail: Text(verbatim: "name@example.com"), trailing: .chevron),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.key), title: Text("Global API Key"),
                                         trailing: .value(Text("Only on This Device"))),
                    OnboardingPreviewRow(leading: .icon(biometryIcon), title: Text("App Lock"),
                                         trailing: .value(Text("On"))),
                    OnboardingPreviewRow(leading: .icon(AppSymbol.shield), title: Text("Two-Factor Authentication"),
                                         trailing: .value(Text("On")))
                ])
            )
        ]
    }
}
