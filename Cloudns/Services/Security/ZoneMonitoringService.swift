import Foundation

/// Standalone Health Checks (`zones/{zone_id}/healthchecks`) and client-side security
/// (`zones/{zone_id}/page_shield`). Endpoints checked against developers.cloudflare.com on 2026-12-24.
protocol ZoneMonitoringServiceProtocol: Sendable {
    func listHealthChecks(zoneId: String) async throws -> [HealthCheck]
    func createHealthCheck(zoneId: String, body: JSONValue) async throws
    func updateHealthCheck(zoneId: String, id: String, body: JSONValue) async throws
    func patchHealthCheck(zoneId: String, id: String, body: JSONValue) async throws
    func deleteHealthCheck(zoneId: String, id: String) async throws
    func createHealthCheckPreview(zoneId: String, body: JSONValue) async throws -> HealthCheck?
    func getHealthCheckPreview(zoneId: String, id: String) async throws -> HealthCheck?
    func deleteHealthCheckPreview(zoneId: String, id: String) async throws

    func getPageShieldSettings(zoneId: String) async throws -> PageShieldSettings
    func updatePageShieldSettings(zoneId: String, settings: PageShieldSettings) async throws -> PageShieldSettings
    func listPageShieldResources(zoneId: String, kind: PageShieldResourceKind) async throws -> [PageShieldResource]
    func listPageShieldPolicies(zoneId: String) async throws -> [PageShieldPolicy]
    func createPageShieldPolicy(zoneId: String, body: JSONValue) async throws
    func updatePageShieldPolicy(zoneId: String, id: String, body: JSONValue) async throws
    func deletePageShieldPolicy(zoneId: String, id: String) async throws
}

final class ZoneMonitoringService: ZoneMonitoringServiceProtocol {
    static let shared = ZoneMonitoringService()

    private let client = HTTPNetworkClient.shared
    private let factory = AuthenticatedRequestFactory.shared

    private init() {}

    // MARK: Health Checks

    func listHealthChecks(zoneId: String) async throws -> [HealthCheck] {
        // per_page must be a multiple of 5 (max 1000).
        let raw: [JSONValue] = try await PaginatedFetch.allPages(path: "zones/\(zoneId)/healthchecks", perPage: 50)
        return raw.compactMap(HealthCheck.init(json:))
    }

    func createHealthCheck(zoneId: String, body: JSONValue) async throws {
        _ = try await send(path: "zones/\(zoneId)/healthchecks", method: "POST", body: body)
    }

    func updateHealthCheck(zoneId: String, id: String, body: JSONValue) async throws {
        _ = try await send(path: "zones/\(zoneId)/healthchecks/\(id)", method: "PUT", body: body)
    }

    func patchHealthCheck(zoneId: String, id: String, body: JSONValue) async throws {
        _ = try await send(path: "zones/\(zoneId)/healthchecks/\(id)", method: "PATCH", body: body)
    }

    func deleteHealthCheck(zoneId: String, id: String) async throws {
        _ = try await send(path: "zones/\(zoneId)/healthchecks/\(id)", method: "DELETE", body: nil)
    }

    // MARK: Health Check preview

    // POST zones/{zone_id}/healthchecks/preview (same body as create), GET / DELETE …/preview/{id}.
    // developers.cloudflare.com/api/resources/healthchecks/subresources/previews/ (checked 2026-12-25).
    // A Free zone answers 1002 "health checks disabled for zone" (verified on gun.xx.kg 2026-12-25).

    func createHealthCheckPreview(zoneId: String, body: JSONValue) async throws -> HealthCheck? {
        let raw = try await send(path: "zones/\(zoneId)/healthchecks/preview", method: "POST", body: body)
        return raw.flatMap(HealthCheck.init(json:))
    }

    func getHealthCheckPreview(zoneId: String, id: String) async throws -> HealthCheck? {
        let raw = try await send(path: "zones/\(zoneId)/healthchecks/preview/\(id)", method: "GET", body: nil)
        return raw.flatMap(HealthCheck.init(json:))
    }

    func deleteHealthCheckPreview(zoneId: String, id: String) async throws {
        _ = try await send(path: "zones/\(zoneId)/healthchecks/preview/\(id)", method: "DELETE", body: nil)
    }

    // MARK: Page Shield

    func getPageShieldSettings(zoneId: String) async throws -> PageShieldSettings {
        let raw = try await send(path: "zones/\(zoneId)/page_shield", method: "GET", body: nil)
        return PageShieldSettings(json: raw ?? .object([:]))
    }

    func updatePageShieldSettings(zoneId: String, settings: PageShieldSettings) async throws -> PageShieldSettings {
        let raw = try await send(path: "zones/\(zoneId)/page_shield", method: "PUT", body: settings.body)
        return raw.map(PageShieldSettings.init(json:)) ?? settings
    }

    func listPageShieldResources(zoneId: String, kind: PageShieldResourceKind) async throws -> [PageShieldResource] {
        let raw: [JSONValue] = try await PaginatedFetch.allPages(
            path: "zones/\(zoneId)/page_shield/\(kind.rawValue)", perPage: 100, maxPages: 5
        )
        return raw.compactMap { PageShieldResource(json: $0, kind: kind) }
    }

    func listPageShieldPolicies(zoneId: String) async throws -> [PageShieldPolicy] {
        let request = try factory.createAuthenticatedRequest(path: "zones/\(zoneId)/page_shield/policies")
        let (raw, _): ([JSONValue]?, ResultInfo?) = try await client.performRequest(request)
        return (raw ?? []).compactMap(PageShieldPolicy.init(json:))
    }

    // Content security rules: POST zones/{zone_id}/page_shield/policies, PUT / DELETE …/policies/{id}.
    // Body: action ("allow" | "log" | "add_reporting_directives"), description, enabled, expression, value.
    // developers.cloudflare.com/api/resources/page_shield/subresources/policies/ (checked 2026-12-25).
    // A zone without the Advanced add-on answers "exceeded the maximum number of rules in the phase
    // http_response_page_shield: 1 out of 0" (verified on gun.xx.kg 2026-12-25; nothing was created).

    func createPageShieldPolicy(zoneId: String, body: JSONValue) async throws {
        _ = try await send(path: "zones/\(zoneId)/page_shield/policies", method: "POST", body: body)
    }

    func updatePageShieldPolicy(zoneId: String, id: String, body: JSONValue) async throws {
        _ = try await send(path: "zones/\(zoneId)/page_shield/policies/\(id)", method: "PUT", body: body)
    }

    func deletePageShieldPolicy(zoneId: String, id: String) async throws {
        _ = try await send(path: "zones/\(zoneId)/page_shield/policies/\(id)", method: "DELETE", body: nil)
    }

    // MARK: Helpers

    private func send(path: String, method: String, body: JSONValue?) async throws -> JSONValue? {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0.foundationObject) }
        let request = try factory.createAuthenticatedRequest(path: path, method: method, body: data)
        let (raw, _): (JSONValue?, ResultInfo?) = try await client.performRequest(request)
        return raw
    }
}
