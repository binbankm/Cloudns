import SwiftUI

// MARK: - Zone resource lists

// Each spec documents its endpoints and the official page it was checked against (2026-12-26).
// All endpoints list "API Email + API Key" (Global API Key) as a supported authentication method.

enum ZoneResourceSpecs {
    // MARK: Workers routes

    /// `GET/POST zones/{zone_id}/workers/routes`, `PUT/DELETE …/routes/{route_id}`; body `pattern` (required)
    /// and `script` (optional). The list is answered in one response (no pagination).
    /// https://developers.cloudflare.com/api/workers/routes/ — plan limits are not documented.
    static func workerRoutes(
        zoneId: String,
        accountId: String?,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "zones/\(zoneId)/workers/routes"
        return ResourceSpec(
            title: "Workers Routes",
            itemTitle: "Route",
            icon: AppIcon.workers.symbol,
            hintSummary: "Run a Worker on requests that match a URL pattern on this domain.",
            docsURL: URL(string: "https://developers.cloudflare.com/workers/configuration/routing/routes/"),
            emptyTitle: "No Workers Routes",
            emptyDescription: "Add a route to run a Worker on part of this domain.",
            fields: [
                ResourceField(path: "pattern", title: "Pattern", kind: .text(technical: true),
                              prompt: "example.com/*", isRequired: true,
                              footnote: LocalizedStringKey("Patterns look like example.com/* or *.example.com/api/*. "
                                  + "A route that is proxied through Cloudflare runs the selected Worker "
                                  + "before the request reaches your origin.")),
                ResourceField(path: "script", title: "Worker", kind: .choice([]), prompt: "my-worker",
                              footnote: "Leave empty to keep the route without a Worker.",
                              // Explicit null = route without a Worker (also documented for
                              // empty/omitted, but null cannot be read as "keep the old one").
                              clearedValue: .null)
            ],
            rowTitle: { $0.text(at: "pattern") ?? "—" },
            // A route without a Worker is a real state (it runs nothing), not a blank.
            rowSubtitle: { item in item.text(at: "script") ?? String(localized: "None") },
            detailRows: { item in
                AccountResourceSpecs.detailRows(for: item, fields: [("Worker", "script"), ("ID", "id")])
            },
            loadChoices: accountId.map { workerScriptChoices(accountId: $0, client: client) },
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PUT", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Shared choice loaders

extension ZoneResourceSpecs {
    /// The account's Worker script names for a `script` picker.
    static func workerScriptChoices(
        accountId: String,
        client: CloudflareJSONClientProtocol,
        field: String = "script"
    ) -> @Sendable () async throws -> [String: [ResourceChoice]] {
        {
            let scripts = try await client.list("accounts/\(accountId)/workers/scripts")
            let names = scripts.compactMap { $0.text(at: "id") }.sorted()
            return [field: names.map { ResourceChoice(value: $0, title: $0, isVerbatim: true) }]
        }
    }
}

// MARK: - Pages

/// Workers routes of one zone.
struct WorkerRoutesZoneView: View {
    let zone: Zone

    var body: some View {
        ResourceListView(spec: ZoneResourceSpecs.workerRoutes(zoneId: zone.id, accountId: zone.account?.id))
    }
}
