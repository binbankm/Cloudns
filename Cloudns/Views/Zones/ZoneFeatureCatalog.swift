import SwiftUI

// MARK: - ZoneFeature

/// One settings page reachable from the zone page. Titles and subtitles are string keys, so the
/// search field can match the localized text and the English key alike.
enum ZoneFeature: String, CaseIterable, Identifiable {
    case traffic
    case records
    case dnssec
    case dnsSettings
    case securityEvents
    case waf
    case managedRules
    case rateLimiting
    case ipAccessRules
    case securitySettings
    case sslOverview
    case edgeCertificates
    case originPulls
    case speed
    case caching
    case rules
    case network
    case loadBalancing
    case emailRouting
    case clientSideSecurity
    case scrapeShield
    case healthChecks
    case workerRoutes
    case customHostnames
    case logpush
    case advanced

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .traffic: return "Traffic"
        case .records: return "Records"
        case .dnssec: return "DNSSEC"
        case .dnsSettings: return "DNS Settings"
        case .securityEvents: return "Security Events"
        case .waf: return "WAF"
        case .managedRules: return "Managed Rules"
        case .rateLimiting: return "Rate Limiting"
        case .ipAccessRules: return "IP Access Rules"
        case .securitySettings: return "Security Settings"
        case .sslOverview: return "Overview"
        case .edgeCertificates: return "Edge Certificates"
        case .originPulls: return "Authenticated Origin Pulls"
        case .speed: return "Speed"
        case .caching: return "Caching"
        case .rules: return "Rules"
        case .network: return "Network"
        case .loadBalancing: return "Load Balancing"
        case .emailRouting: return "Email Routing"
        case .clientSideSecurity: return "Client-Side Security"
        case .scrapeShield: return "Scrape Shield"
        case .healthChecks: return "Health Checks"
        case .workerRoutes: return "Workers Routes"
        case .customHostnames: return "Custom Hostnames"
        case .logpush: return "Logpush"
        case .advanced: return "Advanced"
        }
    }

    var subtitleKey: String {
        switch self {
        case .traffic: return "Requests, bandwidth, and threats"
        case .records: return "A, CNAME, MX, and TXT records"
        case .dnssec: return "Sign DNS records to prevent spoofing"
        case .dnsSettings: return "CNAME flattening, nameserver TTL, and SOA"
        case .securityEvents: return "Firewall activity and triggered rules"
        case .waf: return "Custom firewall rules"
        case .managedRules: return "Deployed managed rulesets and overrides"
        case .rateLimiting: return "Throttle excessive request rates"
        case .ipAccessRules: return "Allow or block by IP, ASN, and country"
        case .securitySettings: return "Security level and Bot Fight Mode"
        case .sslOverview: return "Encryption mode and HTTPS settings"
        case .edgeCertificates: return "Universal, ACM, and custom certificates"
        case .originPulls: return "Client certificates for requests to your origin"
        case .speed: return "Rocket Loader, Early Hints, and Polish"
        case .caching: return "Cache level, browser TTL, and cache purge"
        case .rules: return "Transform, cache, redirect, and snippets"
        case .network: return "IPv6, WebSockets, HTTP/2, and HTTP/3"
        case .loadBalancing: return "Distribute traffic across origins"
        case .emailRouting: return "Forward addresses to your inbox"
        case .clientSideSecurity: return "Monitor scripts, connections, and cookies"
        case .scrapeShield: return "Email obfuscation and hotlink protection"
        case .healthChecks: return "Probe origin availability from the edge"
        case .workerRoutes: return "Run Workers on URL patterns"
        case .customHostnames: return "Customer domains with managed SSL (Cloudflare for SaaS)"
        case .logpush: return "Push domain logs to storage (usage-based billing)"
        case .advanced: return "Pause proxy and delete domain"
        }
    }

    var title: LocalizedStringKey { LocalizedStringKey(titleKey) }
    var subtitle: LocalizedStringKey { LocalizedStringKey(subtitleKey) }

    var icon: String {
        switch self {
        case .traffic: return AppIcon.traffic.symbol
        case .records: return AppIcon.dnsRecords.symbol
        case .dnssec: return AppIcon.dnssec.symbol
        case .dnsSettings: return AppIcon.dnsSettings.symbol
        case .securityEvents: return AppIcon.securityEvents.symbol
        case .waf: return AppIcon.waf.symbol
        case .managedRules: return AppIcon.managedRules.symbol
        case .rateLimiting: return AppIcon.rateLimiting.symbol
        case .ipAccessRules: return AppIcon.ipAccessRules.symbol
        case .securitySettings: return AppIcon.securitySettings.symbol
        case .sslOverview: return AppIcon.sslOverview.symbol
        case .edgeCertificates: return AppIcon.edgeCertificates.symbol
        case .originPulls: return AppIcon.originPulls.symbol
        case .speed: return AppIcon.speed.symbol
        case .caching: return AppIcon.caching.symbol
        case .rules: return AppIcon.rules.symbol
        case .network: return AppIcon.networkSettings.symbol
        case .loadBalancing: return AppIcon.loadBalancing.symbol
        case .emailRouting: return AppIcon.emailRouting.symbol
        case .clientSideSecurity: return AppIcon.clientSideSecurity.symbol
        case .scrapeShield: return AppIcon.scrapeShield.symbol
        case .healthChecks: return AppIcon.healthChecks.symbol
        case .workerRoutes: return AppIcon.workers.symbol
        case .customHostnames: return AppIcon.customHostnames.symbol
        case .logpush: return AppIcon.logpush.symbol
        case .advanced: return AppIcon.advanced.symbol
        }
    }

    /// The Cloudflare feature that decides whether the whole page is part of the zone's plan.
    /// `nil` for pages every plan has (paid options inside them are handled on the page).
    var planFeature: CloudflareFeature? {
        switch self {
        case .loadBalancing: return .loadBalancing
        case .healthChecks: return .healthChecks
        case .customHostnames: return .customHostnames
        case .logpush: return .logpush
        // Whole-page features available from Free: the badge says so instead
        // of leaving the entry unlabelled next to paid ones.
        case .records: return .dnsRecords
        case .waf: return .wafCustomRules
        case .rateLimiting: return .rateLimitingRules
        case .scrapeShield: return .emailObfuscation
        // Mixed pages (Speed, Network, Rules, Edge Certificates, Managed
        // Rules, IP Access, Client-Side Security…) stay unbadged here: a
        // single tier would misstate the paid options inside, which carry
        // their own badges on the page.
        default: return nil
        }
    }

    var group: ZoneFeatureGroup {
        switch self {
        case .traffic, .logpush: return .analytics
        case .records, .dnssec, .dnsSettings: return .dns
        case .securityEvents, .waf, .managedRules, .rateLimiting, .ipAccessRules, .securitySettings, .clientSideSecurity, .healthChecks:
            return .security
        case .sslOverview, .edgeCertificates, .originPulls, .customHostnames: return .ssl
        case .speed, .caching, .rules, .workerRoutes: return .performance
        case .network, .loadBalancing: return .network
        case .emailRouting: return .email
        case .scrapeShield: return .content
        case .advanced: return .advanced
        }
    }

    /// `true` only when the plan is known and Cloudflare documents the page as not included.
    /// An unknown plan never hides anything.
    func isNotIncluded(in tier: PlanTier) -> Bool {
        guard let planFeature else { return false }
        return CloudflareFeatureCatalog.isBlocked(planFeature, tier: tier)
    }

    /// Search over the localized and English title and subtitle.
    func matches(_ rawQuery: String) -> Bool {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let title = Bundle.main.localizedString(forKey: titleKey, value: titleKey, table: nil)
        let subtitle = Bundle.main.localizedString(forKey: subtitleKey, value: subtitleKey, table: nil)
        // The group name too: "SSL" / "DNS" must find pages whose own title
        // ("Overview", "Records") never spells the group out.
        let groupTitle = Bundle.main.localizedString(forKey: group.titleKey, value: group.titleKey, table: nil)
        return [title, subtitle, titleKey, subtitleKey, groupTitle, group.titleKey]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }

    @ViewBuilder
    @MainActor
    func destination(zone: Zone) -> some View {
        switch self {
        case .traffic: ZoneAnalyticsView(zoneId: zone.id, zoneName: zone.name)
        case .records: DNSRecordsView(zoneId: zone.id, zoneName: zone.name)
        case .dnssec: DNSSECView(zoneId: zone.id, zoneName: zone.name)
        case .dnsSettings: ZoneDNSSettingsView(zoneId: zone.id)
        case .securityEvents: SecurityEventsView(zoneId: zone.id)
        case .waf: WAFCustomRulesView(zoneId: zone.id)
        case .managedRules: ManagedWAFRulesView(zoneId: zone.id)
        case .rateLimiting: RateLimitingRulesView(zoneId: zone.id)
        case .ipAccessRules: IPAccessRulesView(zoneId: zone.id)
        case .securitySettings: SecuritySettingsView(zoneId: zone.id)
        case .sslOverview: SSLSettingsView(zoneId: zone.id)
        case .edgeCertificates: EdgeCertificatesView(zoneId: zone.id)
        case .originPulls: AuthenticatedOriginPullsView(zoneId: zone.id)
        case .speed: SpeedSettingsView(zoneId: zone.id)
        case .caching: CachingView(zoneId: zone.id)
        case .rules: RulesHubView(zoneId: zone.id)
        case .network: NetworkCenterView(zoneId: zone.id, zoneName: zone.name)
        case .loadBalancing: LoadBalancerView(zoneId: zone.id)
        case .emailRouting: EmailRoutingView(zoneId: zone.id, zoneName: zone.name)
        case .clientSideSecurity: PageShieldView(zoneId: zone.id)
        case .scrapeShield: ScrapeShieldView(zoneId: zone.id)
        case .healthChecks: HealthChecksView(zoneId: zone.id)
        case .workerRoutes: WorkerRoutesZoneView(zone: zone)
        case .customHostnames: CustomHostnamesView(zoneId: zone.id)
        case .logpush: ResourceListView(spec: ZoneResourceSpecs.zoneLogpushJobs(zoneId: zone.id))
        case .advanced: AdvancedZoneSettingsView(zoneId: zone.id, zoneName: zone.name, initialPaused: zone.paused)
        }
    }
}

// MARK: - ZoneFeatureGroup

/// The nine entries on the zone page, in the same order as before the redesign.
/// A group with one page opens it directly.
enum ZoneFeatureGroup: String, CaseIterable, Identifiable {
    case analytics
    case dns
    case security
    case ssl
    case performance
    case network
    case email
    case content
    case advanced

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .analytics: return "Analytics"
        case .dns: return "DNS"
        case .security: return "Security"
        case .ssl: return "SSL/TLS"
        case .performance: return "Performance"
        case .network: return "Network"
        case .email: return "Email"
        case .content: return "Content"
        case .advanced: return "Advanced"
        }
    }

    var title: LocalizedStringKey { LocalizedStringKey(titleKey) }

    var icon: String {
        switch self {
        case .analytics: return AppIcon.traffic.symbol
        case .dns: return AppIcon.dnsRecords.symbol
        case .security: return AppIcon.waf.symbol
        case .ssl: return AppIcon.sslOverview.symbol
        case .performance: return AppIcon.speed.symbol
        case .network: return AppIcon.networkSettings.symbol
        case .email: return AppSymbol.email
        case .content: return AppIcon.scrapeShield.symbol
        case .advanced: return AppIcon.advanced.symbol
        }
    }

    var features: [ZoneFeature] {
        ZoneFeature.allCases.filter { $0.group == self }
    }

    /// The page a single-page group opens directly; `nil` for groups with several pages.
    var singleFeature: ZoneFeature? {
        features.count == 1 ? features.first : nil
    }

    /// Pages of the group that the zone's plan includes (all of them while the plan is unknown).
    func includedFeatures(tier: PlanTier) -> [ZoneFeature] {
        features.filter { !$0.isNotIncluded(in: tier) }
    }

    /// Pages Cloudflare documents as not part of the zone's (known) plan; folded on the group page.
    func notIncludedFeatures(tier: PlanTier) -> [ZoneFeature] {
        features.filter { $0.isNotIncluded(in: tier) }
    }
}
