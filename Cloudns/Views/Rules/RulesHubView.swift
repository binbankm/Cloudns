import SwiftUI

struct RulesHubView: View {
    let zoneId: String

    var body: some View {
        UnifiedCardPage {
            UnifiedCardGroup {
                NavigationLink {
                    TransformRulesView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "Transform Rules",
                        subtitle: "Modify request & response headers, rewrite URLs",
                        systemImage: AppIcon.transformRules.symbol,
                        identifier: "zone-nav-\(AppIcon.transformRules.symbol)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    ManagedTransformsView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "Managed Transforms",
                        subtitle: "Common request and response headers in one switch",
                        systemImage: AppIcon.managedTransforms.symbol,
                        identifier: "zone-nav-\(AppIcon.managedTransforms.symbol)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    URLNormalizationView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "URL Normalization",
                        subtitle: "Standardize request URLs before rules run",
                        systemImage: AppIcon.urlNormalization.symbol,
                        identifier: "zone-nav-\(AppIcon.urlNormalization.symbol)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    CacheRulesView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "Cache Rules",
                        subtitle: "Custom cache behavior per URL pattern",
                        systemImage: AppIcon.cacheRules.symbol,
                        identifier: "zone-nav-\(AppIcon.cacheRules.symbol)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    RedirectRulesView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "Redirect Rules",
                        subtitle: "Static & dynamic 301/302 URL redirects",
                        systemImage: AppIcon.redirectRules.symbol,
                        identifier: "zone-nav-\(AppIcon.redirectRules.symbol)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                ForEach(Array(PhaseRuleKind.allCases.enumerated()), id: \.element.id) { index, kind in
                    if index > 0 {
                        UnifiedCardDivider()
                    }
                    NavigationLink {
                        PhaseRulesView(zoneId: zoneId, kind: kind)
                    } label: {
                        UnifiedEntryRow(
                            title: Text(kind.title),
                            subtitle: Text(kind.subtitle),
                            systemImage: kind.icon,
                            badge: kind.feature == .customErrorRules
                                ? PlanBadge(feature: kind.feature, zoneId: zoneId) : nil,
                            identifier: "zone-nav-\(kind.icon)"
                        ) {
                            EmptyView()
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                }

                UnifiedCardDivider()

                NavigationLink {
                    SnippetsListView(zoneId: zoneId)
                } label: {
                    UnifiedEntryRow(
                        "Edge Snippets",
                        subtitle: "Lightweight JavaScript on HTTP requests",
                        systemImage: AppIcon.snippets.symbol,
                        badge: PlanBadge(feature: .snippets, zoneId: zoneId),
                        identifier: "zone-nav-\(AppIcon.snippets.symbol)"
                    ) {
                        EmptyView()
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle("Rules")
        .navigationBarTitleDisplayMode(.inline)
        .loadsZonePlan(zoneId)
    }
}
