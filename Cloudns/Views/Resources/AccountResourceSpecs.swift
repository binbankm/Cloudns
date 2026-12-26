import Foundation
import SwiftUI

// MARK: - Account resource lists

// Each spec documents its endpoints and the official page it was checked against (2026-12-26,
// api-research sections 7-10). All endpoints list "API Email + API Key" (Global API Key) as a
// supported authentication method.

enum AccountResourceSpecs {}

// MARK: - Logpush jobs

extension AccountResourceSpecs {
    /// `GET/POST accounts/{account_id}/logpush/jobs`, `PUT/DELETE …/jobs/{job_id}`; body `name`,
    /// `dataset`, `destination_conf` (required), `enabled`, `output_options`. The list is answered in
    /// one response (no pagination). Usage-based pricing on every plan (25 GB/month included per
    /// destination kind); workers_trace_events needs Workers Paid.
    /// https://developers.cloudflare.com/api/resources/logpush/
    static func logpushJobs(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/logpush/jobs"
        return ResourceSpec(
            title: "Logpush Jobs",
            itemTitle: "Logpush Job",
            icon: AppIcon.logpush.symbol,
            hintSummary: "Export Cloudflare logs to R2, S3, GCS or another destination.",
            hintDetail: """
            Each job exports one dataset to one destination. Some destinations first need an ownership \
            challenge, which this app doesn't perform yet — create those jobs in the dashboard. \
            Workers trace events require the Workers Paid plan.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/logs/logpush/"),
            notice: """
            Logpush is billed by usage. Every account includes 25 GB per month to internal destinations \
            (R2, Pipelines) and 25 GB to external destinations; beyond that it's $0.03/GB and $0.10/GB. \
            Destination charges are extra.
            """,
            emptyTitle: "No Logpush Jobs",
            emptyDescription: "Add a job to export logs to R2, S3 or another destination.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false), prompt: "HTTP logs to R2"),
                ResourceField(
                    path: "dataset", title: "Dataset", kind: .choice(verbatimChoices(logpushDatasets)),
                    isRequired: true,
                    footnote: "What to export. Some datasets need the matching product (Zero Trust, Magic, Email Security)."
                ),
                ResourceField(
                    path: "destination_conf", title: "Destination", kind: .text(technical: true),
                    prompt: "s3://my-bucket/logs?region=us-east-1", isRequired: true,
                    footnote: "Where logs are delivered, as a destination URI (R2, S3, GCS, Azure, Splunk and more)."
                ),
                ResourceField(path: "enabled", title: "Enabled", kind: .toggle, defaultValue: .bool(true)),
                ResourceField(
                    path: "output_options", title: "Output Options", kind: .json,
                    footnote: "Optional JSON, for example {\"output_type\": \"ndjson\", \"timestamp_format\": \"rfc3339\"}. Leave empty for the defaults."
                )
            ],
            rowTitle: { $0.text(at: "name") ?? $0.text(at: "dataset") ?? "—" },
            rowSubtitle: { item in
                let state = item["enabled"]?.boolValue == true
                    ? String(localized: "Enabled") : String(localized: "Disabled")
                return subtitle([item.text(at: "dataset"), state])
            },
            detailRows: { item in
                detailRows(for: item, fields: [
                    ("Dataset", "dataset"), ("Destination", "destination_conf"), ("Enabled", "enabled"),
                    ("Error", "error_message"), ("Last Complete", "last_complete"), ("Last Error", "last_error"),
                    ("ID", "id")
                ])
            },
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PUT", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }

    /// All 39 datasets from the create-job reference, `http_requests` first so it is the default.
    static var logpushDatasets: [String] { [
        "http_requests", "access_requests", "account_abuse_protection_events", "ai_gateway_events",
        "audit_logs", "audit_logs_v2", "biso_user_actions", "casb_findings", "device_posture_results",
        "dex_application_tests", "dex_device_state_events", "dlp_forensic_copies", "dns_firewall_logs",
        "dns_logs", "email_security_alerts", "email_security_post_delivery_events", "firewall_events",
        "gateway_dns", "gateway_http", "gateway_network", "ipsec_logs", "magic_bgp_logs",
        "magic_ids_detections", "mcp_portal_logs", "mnm_flow_logs", "nel_reports",
        "network_analytics_logs", "page_shield_events", "sinkhole_http_logs", "spectrum_events",
        "ssh_logs", "turnstile_events", "warp_config_changes", "warp_toggle_changes",
        "websocket_analytics", "workers_trace_events", "zaraz_events", "zero_trust_network_sessions",
        "zero_trust_risk_events"
    ] }
}

// MARK: - Access groups

extension AccountResourceSpecs {
    /// `GET/POST accounts/{account_id}/access/groups`, `PUT/DELETE …/groups/{group_id}`; update is a
    /// whole-object replace. Body `name` + `include` (required), `exclude`, `require`, `is_default`.
    /// The list accepts `page`/`per_page` (default 1000), so one page covers the 300-group limit.
    /// https://developers.cloudflare.com/api/resources/zero_trust/subresources/access/subresources/groups/
    static func accessGroups(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/access/groups"
        return ResourceSpec(
            title: "Access Groups",
            itemTitle: "Access Group",
            icon: AppIcon.accessGroups.symbol,
            hintSummary: "Reusable rule groups for Access policies: who is included, excluded or required.",
            hintDetail: """
            Rules are JSON arrays of single-key objects, for example \
            [{"email_domain": {"domain": "example.com"}}], [{"email": {"email": "user@example.com"}}], \
            [{"ip": {"ip": "203.0.113.0/24"}}], [{"geo": {"country_code": "US"}}] or [{"everyone": {}}]. \
            Requires a Zero Trust organization on this account; the free plan includes up to 50 users. \
            Up to 300 groups per account.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/api/resources/zero_trust/subresources/access/subresources/groups/"),
            emptyTitle: "No Access Groups",
            emptyDescription: "Add a group to reuse the same rules across Access policies.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false),
                              prompt: "Engineering", isRequired: true),
                ResourceField(
                    path: "include", title: "Include Rules", kind: .json, isRequired: true,
                    footnote: "Anyone matching any of these rules is included.",
                    defaultValue: .text("[{\"everyone\": {}}]")
                ),
                ResourceField(
                    path: "exclude", title: "Exclude Rules", kind: .json,
                    footnote: "Anyone matching any of these rules is excluded, even if included above."
                ),
                ResourceField(
                    path: "require", title: "Require Rules", kind: .json,
                    footnote: "Everyone must also match all of these rules."
                ),
                // Sent on every PUT so editing a group never silently clears its default flag.
                ResourceField(path: "is_default", title: "Default Group", kind: .toggle)
            ],
            rowTitle: { $0.text(at: "name") ?? "—" },
            rowSubtitle: { item in
                let kinds = (item["include"]?.arrayValue ?? []).compactMap { $0.objectValue?.keys.first }
                return kinds.isEmpty ? nil : kinds.joined(separator: ", ")
            },
            detailRows: { item in
                detailRows(for: item, fields: [("Name", "name"), ("Default Group", "is_default"), ("ID", "id")])
            },
            api: ResourceAPI(
                list: { try await client.list(base, query: [URLQueryItem(name: "per_page", value: "1000")]) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PUT", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Identity providers

extension AccountResourceSpecs {
    /// `GET/POST accounts/{account_id}/access/identity_providers`, `PUT/DELETE …/{provider_id}`; body
    /// `name`, `type` (17 values, fixed after creation) and `config` (shape depends on the type).
    /// `read_only` providers are managed by Cloudflare, so editing or deleting them fails. List
    /// pagination is undocumented; the account limit is 50 providers.
    /// https://developers.cloudflare.com/api/resources/zero_trust/subresources/identity_providers/
    static func identityProviders(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/access/identity_providers"
        return ResourceSpec(
            title: "Identity Providers",
            itemTitle: "Identity Provider",
            icon: AppIcon.identityProviders.symbol,
            hintSummary: "How people sign in to Access applications: one-time PIN, Google, GitHub, OIDC, SAML and more.",
            hintDetail: """
            Configuration is JSON and depends on the type: GitHub and Google take \
            {"client_id": "...", "client_secret": "..."}, one-time PIN takes {}. Providers marked \
            read-only are managed by Cloudflare and can't be edited or deleted here. Requires a Zero \
            Trust organization on this account; up to 50 providers per account.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/api/resources/zero_trust/subresources/identity_providers/"),
            emptyTitle: "No Identity Providers",
            emptyDescription: "Add a provider so people can sign in to your Access applications.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false),
                              prompt: "Company Google", isRequired: true),
                ResourceField(
                    path: "type", title: "Type",
                    kind: .choice(verbatimChoices([
                        "onetimepin", "azureAD", "saml", "centrify", "facebook", "github", "google-apps",
                        "google", "linkedin", "oidc", "duo", "okta", "onelogin", "pingone", "yandex",
                        "cloudflare", "passkeys"
                    ])),
                    isRequired: true, isEditableAfterCreate: false
                ),
                ResourceField(
                    path: "config", title: "Configuration", kind: .json, isRequired: true,
                    footnote: "JSON object for this provider type. It can contain secrets, so treat it like a password.",
                    defaultValue: .text("{}")
                )
            ],
            rowTitle: { $0.text(at: "name") ?? "—" },
            rowSubtitle: { item in
                let readOnly = item["read_only"]?.boolValue == true ? String(localized: "Read-only") : nil
                return subtitle([item.text(at: "type"), readOnly])
            },
            detailRows: { item in
                detailRows(for: item, fields: [
                    ("Name", "name"), ("Type", "type"), ("Read-only", "read_only"), ("ID", "id")
                ])
            },
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PUT", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Gateway lists

extension AccountResourceSpecs {
    /// `GET/POST accounts/{account_id}/gateway/lists`, `PUT/DELETE …/lists/{list_id}`; body `name`,
    /// `type` (9 values, create only — the PUT body has no `type`), `description`, `items` as
    /// `[{"value": …}]`. A PUT without `items` leaves entries untouched; a non-empty `items`
    /// replaces the whole list. List pagination parameters are undocumented.
    /// https://developers.cloudflare.com/api/resources/zero_trust/subresources/gateway/subresources/lists/
    static func gatewayLists(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/gateway/lists"
        return ResourceSpec(
            title: "Gateway Lists",
            itemTitle: "Gateway List",
            icon: AppIcon.gatewayLists.symbol,
            hintSummary: "Reusable lists of domains, IPs, URLs and more for Gateway policies.",
            hintDetail: """
            Lists belong to Zero Trust (the free plan includes up to 50 users). Up to 100 lists per \
            account, with 1,000 items per list (5,000 on Enterprise).
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/api/resources/zero_trust/subresources/gateway/subresources/lists/"),
            emptyTitle: "No Gateway Lists",
            emptyDescription: "Add a list to reference it from Gateway DNS, HTTP and network policies.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false),
                              prompt: "Blocked domains", isRequired: true),
                ResourceField(
                    path: "type", title: "Type",
                    kind: .choice(verbatimChoices([
                        "DOMAIN", "IP", "URL", "EMAIL", "SERIAL", "CATEGORY", "LOCATION", "DEVICE", "AAGUID"
                    ])),
                    isRequired: true, isEditableAfterCreate: false
                ),
                ResourceField(path: "description", title: "Description", kind: .text(technical: false)),
                ResourceField(
                    path: "items", title: "Items", kind: .list, prompt: "example.com, example.org",
                    footnote: """
                    Comma-separated values. Current items aren't loaded here: leave this empty to keep them, \
                    or enter values to replace the whole list.
                    """
                )
            ],
            rowTitle: { $0.text(at: "name") ?? "—" },
            rowSubtitle: { item in
                let count = item.text(at: "count").map { String(localized: "\($0) items") }
                return subtitle([item.text(at: "type"), count])
            },
            detailRows: { item in
                detailRows(for: item, fields: [
                    ("Type", "type"), ("Items", "count"), ("Description", "description"),
                    ("Created", "created_at"), ("Updated", "updated_at"), ("ID", "id")
                ])
            },
            api: ResourceAPI(
                list: { try await client.list(base) },
                create: { body in
                    try await client.send(base, method: "POST", body: gatewayListBody(body, droppingEmptyItems: false))
                },
                update: { id, body in
                    try await client.send("\(base)/\(id)", method: "PUT",
                                          body: gatewayListBody(body, droppingEmptyItems: true))
                },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }

    /// The editor's `items` is a string array; the API wants `[{"value": …}]`. On update an empty
    /// array drops the key entirely, because a PUT without `items` keeps the existing entries.
    static func gatewayListBody(_ body: JSONValue, droppingEmptyItems: Bool) -> JSONValue {
        guard var object = body.objectValue else { return body }
        let values = object["items"]?.arrayValue?.compactMap(\.stringValue) ?? []
        if values.isEmpty, droppingEmptyItems {
            object["items"] = nil
        } else {
            object["items"] = .array(values.map { .object(["value": .string($0)]) })
        }
        return .object(object)
    }
}

// MARK: - Tunnel private routes

extension AccountResourceSpecs {
    /// `GET/POST accounts/{account_id}/teamnet/routes`, `PATCH/DELETE …/routes/{route_id}`; body
    /// `network` + `tunnel_id` (required), `comment`, `virtual_network_id`. The PATCH body does not
    /// list `tunnel_id`, so it is fixed after creation. The list is paginated (`result_info`,
    /// `per_page` up to 1000).
    /// https://developers.cloudflare.com/api/network/routes/cidr/methods/list/
    static func tunnelRoutes(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/teamnet/routes"
        return ResourceSpec(
            title: "Tunnel Routes",
            itemTitle: "Tunnel Route",
            icon: AppIcon.tunnelRoutes.symbol,
            hintSummary: "Route private IP ranges to a Cloudflare Tunnel so WARP devices can reach them.",
            hintDetail: """
            The network is a private CIDR range, for example 10.0.0.0/24, reachable through the \
            selected tunnel. Requires Zero Trust with WARP. CIDR and hostname routes share a limit of \
            50,000 per account.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/api/network/routes/cidr/methods/list/"),
            emptyTitle: "No Tunnel Routes",
            emptyDescription: "Add a route to make a private network reachable through a tunnel.",
            fields: [
                ResourceField(
                    path: "network", title: "Network", kind: .text(technical: true), prompt: "10.0.0.0/24",
                    isRequired: true, footnote: "Private IPv4 or IPv6 CIDR range."
                ),
                ResourceField(
                    path: "tunnel_id", title: "Tunnel", kind: .choice([]), prompt: "Tunnel ID",
                    isRequired: true, isEditableAfterCreate: false,
                    footnote: "The tunnel that can reach this network. To move a route to another tunnel, delete and recreate it."
                ),
                ResourceField(
                    path: "comment", title: "Comment", kind: .text(technical: false), prompt: "Office LAN",
                    footnote: "Optional, up to 100 characters."
                ),
                ResourceField(
                    path: "virtual_network_id", title: "Virtual Network", kind: .choice([]),
                    prompt: "Virtual network ID", footnote: "Optional virtual network this route belongs to."
                )
            ],
            rowTitle: { $0.text(at: "network") ?? "—" },
            rowSubtitle: { item in
                subtitle([item.text(at: "tunnel_name") ?? item.text(at: "tunnel_id"),
                          item.text(at: "virtual_network_name")])
            },
            detailRows: { item in
                detailRows(for: item, fields: [
                    ("Network", "network"), ("Tunnel", "tunnel_name"), ("Tunnel ID", "tunnel_id"),
                    ("Virtual Network", "virtual_network_name"), ("Comment", "comment"),
                    ("Created", "created_at"), ("ID", "id")
                ])
            },
            loadChoices: tunnelRouteChoices(accountId: accountId, client: client),
            updateSendsChangesOnly: true,
            api: ResourceAPI(
                list: { try await client.listAllPages(base, perPage: 1000) },
                create: { body in try await client.send(base, method: "POST", body: body) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PATCH", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }

    /// Tunnel and virtual-network pickers. Each list loads on its own: a failure (or an empty list)
    /// leaves that field as a text field the ID can be typed into.
    static func tunnelRouteChoices(
        accountId: String,
        client: CloudflareJSONClientProtocol
    ) -> @Sendable () async throws -> [String: [ResourceChoice]] {
        {
            var choices: [String: [ResourceChoice]] = [:]
            if let tunnels = try? await client.list("accounts/\(accountId)/cfd_tunnel") {
                choices["tunnel_id"] = tunnels
                    .filter { $0["deleted_at"] == nil || $0["deleted_at"] == .null }
                    .compactMap { tunnel in
                        tunnel.text(at: "id").map {
                            ResourceChoice(value: $0, title: tunnel.text(at: "name") ?? $0, isVerbatim: true)
                        }
                    }
                    .sorted { $0.title < $1.title }
            }
            if let networks = try? await client.listAllPages("accounts/\(accountId)/teamnet/virtual_networks", perPage: 100) {
                choices["virtual_network_id"] = networks
                    .filter { $0["deleted_at"] == nil || $0["deleted_at"] == .null }
                    .compactMap { network in
                        network.text(at: "id").map { id in
                            let name = network.text(at: "name") ?? id
                            let title = network["is_default_network"]?.boolValue == true
                                ? "\(name) (\(String(localized: "Default")))" : name
                            return ResourceChoice(value: id, title: title, isVerbatim: true)
                        }
                    }
                    .sorted { $0.title < $1.title }
            }
            return choices
        }
    }
}

// MARK: - Virtual networks

extension AccountResourceSpecs {
    /// `GET accounts/{account_id}/teamnet/virtual_networks`, `PATCH/DELETE …/{virtual_network_id}`;
    /// PATCH takes `name`, `comment`, `is_default_network`. No create: the endpoint was not verified
    /// against the official reference, so the spec offers edit and delete only. The list returns
    /// `result_info` with `page`/`per_page`.
    /// https://developers.cloudflare.com/api/resources/zero_trust/subresources/networks/subresources/virtual_networks/methods/list/
    static func virtualNetworks(
        accountId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/teamnet/virtual_networks"
        return ResourceSpec(
            title: "Virtual Networks",
            itemTitle: "Virtual Network",
            icon: AppIcon.networkSettings.symbol,
            hintSummary: "Separate private networks with overlapping IP ranges, each with its own routes.",
            hintDetail: """
            Virtual networks group tunnel routes so overlapping private ranges don't clash. Up to 1,000 \
            per account. New virtual networks can't be created in the app yet.
            """,
            docsURL: URL(string: "https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/private-net/"),
            emptyTitle: "No Virtual Networks",
            emptyDescription: "Virtual networks on this account will appear here.",
            fields: [
                ResourceField(path: "name", title: "Name", kind: .text(technical: false),
                              prompt: "Lab network", isRequired: true),
                ResourceField(path: "comment", title: "Comment", kind: .text(technical: false)),
                ResourceField(
                    path: "is_default_network", title: "Default Network", kind: .toggle,
                    footnote: "Make this the account's default virtual network."
                )
            ],
            rowTitle: { $0.text(at: "name") ?? "—" },
            rowSubtitle: { item in
                let marker = item["is_default_network"]?.boolValue == true ? String(localized: "Default") : nil
                return subtitle([marker, item.text(at: "comment")])
            },
            detailRows: { item in
                detailRows(for: item, fields: [
                    ("Name", "name"), ("Default Network", "is_default_network"), ("Comment", "comment"),
                    ("Created", "created_at"), ("ID", "id")
                ])
            },
            updateSendsChangesOnly: true,
            api: ResourceAPI(
                list: { try await client.listAllPages(base, perPage: 100) },
                update: { id, body in try await client.send("\(base)/\(id)", method: "PATCH", body: body) },
                delete: { id in try await client.send("\(base)/\(id)", method: "DELETE") }
            )
        )
    }
}

// MARK: - Shared helpers

extension AccountResourceSpecs {
    /// Choices whose titles are API values shown as-is (dataset ids, provider types, list types).
    static func verbatimChoices(_ values: [String]) -> [ResourceChoice] {
        values.map { ResourceChoice(value: $0, title: $0, isVerbatim: true) }
    }

    /// "Label — value" pairs for the fields present on an item; booleans read as Yes/No.
    static func detailRows(for item: JSONValue, fields: [(String, String)]) -> [(String, String)] {
        fields.compactMap { label, path in
            item.text(at: path).map { value in
                switch value {
                case "true": return (label, String(localized: "Yes"))
                case "false": return (label, String(localized: "No"))
                default: return (label, value)
                }
            }
        }
    }

    /// Row subtitle from the parts that are present, `nil` when there are none.
    static func subtitle(_ parts: [String?]) -> String? {
        let text = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return text.isEmpty ? nil : text
    }
}
