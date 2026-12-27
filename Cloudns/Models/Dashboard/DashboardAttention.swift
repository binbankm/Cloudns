import Foundation

// MARK: - Dashboard "Needs Attention"

/// One thing on the account that deserves a look, built from data the dashboard already has.
struct DashboardAttentionItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case cloudflareIncident
        case pendingZone
        case pausedZone
        case developmentMode
        case failedDeployment
        case certificateExpiring
        case certificateProblem
    }

    let kind: Kind
    /// Zone id for zone items, incident id for incidents.
    let targetId: String
    /// Zone name or incident title, shown as is.
    let title: String

    var id: String { "\(kind.rawValue)_\(targetId)" }
}

enum DashboardAttention {
    /// Incident states that mean "still going on" in the Cloudflare status API
    /// (resolved and postmortem are finished).
    static let openIncidentStates: Set<String> = ["investigating", "identified", "monitoring"]

    /// A certificate expiring within this many days is flagged.
    static let certificateWarningDays = 14

    /// Ordered by urgency: Cloudflare incidents, certificate problems, failed deployments,
    /// pending zones, paused zones, zones in Development Mode.
    static func items(
        zones: [Zone],
        incidents: [CFIncidentItem],
        pagesProjects: [PagesProject] = [],
        certificateAlerts: [DashboardAttentionItem] = []
    ) -> [DashboardAttentionItem] {
        var result: [DashboardAttentionItem] = []
        for incident in incidents where openIncidentStates.contains(incident.status.lowercased()) {
            result.append(DashboardAttentionItem(kind: .cloudflareIncident, targetId: incident.id, title: incident.name))
        }
        result.append(contentsOf: certificateAlerts)
        for project in pagesProjects where project.latestDeploymentFailed {
            result.append(DashboardAttentionItem(kind: .failedDeployment, targetId: project.name, title: project.name))
        }
        for zone in zones where zone.status.lowercased() == "pending" {
            result.append(DashboardAttentionItem(kind: .pendingZone, targetId: zone.id, title: zone.name))
        }
        for zone in zones where zone.paused {
            result.append(DashboardAttentionItem(kind: .pausedZone, targetId: zone.id, title: zone.name))
        }
        for zone in zones where (zone.developmentMode ?? 0) > 0 {
            result.append(DashboardAttentionItem(kind: .developmentMode, targetId: zone.id, title: zone.name))
        }
        return result
    }

    /// Certificate packs on one zone that need a look: a pack that expired or timed out
    /// during validation, issuance or deployment, or a certificate expiring within `certificateWarningDays`.
    /// Only checks packs Cloudflare reports; returns at most one item per zone.
    static func certificateAlert(zone: Zone, packs: [CertificatePack], now: Date = Date()) -> DashboardAttentionItem? {
        let problemStates: Set<String> = [
            "expired", "pending_expiration", "initializing_timed_out",
            "validation_timed_out", "issuance_timed_out", "deployment_timed_out"
        ]
        if packs.contains(where: { problemStates.contains($0.status.lowercased()) }) {
            return DashboardAttentionItem(kind: .certificateProblem, targetId: zone.id, title: zone.name)
        }
        let limit = now.addingTimeInterval(TimeInterval(certificateWarningDays) * 86_400)
        let expiring = packs.lazy
            .flatMap { $0.certificates ?? [] }
            .compactMap { DateFormatters.parseISO8601($0.expires_on) }
            .contains { $0 < limit }
        return expiring ? DashboardAttentionItem(kind: .certificateExpiring, targetId: zone.id, title: zone.name) : nil
    }
}
