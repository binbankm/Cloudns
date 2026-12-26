import SwiftUI

struct RulesHubView: View {
    let zoneId: String

    var body: some View {
        List {
            FeatureHintSection(summary: "Transform, cache, redirect, and snippets")
            Section {
                ZoneNavRowView(
                    title: "Transform Rules",
                    subtitle: "Modify request & response headers, rewrite URLs",
                    icon: AppIcon.transformRules.symbol,
                    destination: TransformRulesView(zoneId: zoneId)
                )
                ZoneNavRowView(
                    title: "Managed Transforms",
                    subtitle: "Common request and response headers in one switch",
                    icon: AppIcon.managedTransforms.symbol,
                    destination: ManagedTransformsView(zoneId: zoneId)
                )
                ZoneNavRowView(
                    title: "URL Normalization",
                    subtitle: "Standardize request URLs before rules run",
                    icon: AppIcon.urlNormalization.symbol,
                    destination: URLNormalizationView(zoneId: zoneId)
                )
                ZoneNavRowView(
                    title: "Cache Rules",
                    subtitle: "Custom cache behavior per URL pattern",
                    icon: AppIcon.cacheRules.symbol,
                    destination: CacheRulesView(zoneId: zoneId)
                )
                ZoneNavRowView(
                    title: "Redirect Rules",
                    subtitle: "Static & dynamic 301/302 URL redirects",
                    icon: AppIcon.redirectRules.symbol,
                    destination: RedirectRulesView(zoneId: zoneId)
                )
                ForEach(PhaseRuleKind.allCases) { kind in
                    ZoneNavRowView(
                        title: kind.title,
                        subtitle: kind.subtitle,
                        icon: kind.icon,
                        planBadge: kind.feature == .customErrorRules ? PlanBadge(feature: kind.feature, zoneId: zoneId) : nil,
                        destination: PhaseRulesView(zoneId: zoneId, kind: kind)
                    )
                }
                ZoneNavRowView(
                    title: "Edge Snippets",
                    subtitle: "Lightweight JavaScript on HTTP requests",
                    icon: AppIcon.snippets.symbol,
                    planBadge: PlanBadge(feature: .snippets, zoneId: zoneId),
                    destination: SnippetsListView(zoneId: zoneId)
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Rules")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
    }
}
