#if DEBUG
import Foundation

// MARK: - Demo Mode (Debug builds only)

/// Debug-only demo mode used by the screenshot UI tests.
///
/// It is compiled only into Debug builds (`#if DEBUG`); Release builds contain none of this code.
/// When the app is launched with `-CloudnsDemoMode`, every request to the Cloudflare API is answered
/// locally by `DemoURLProtocol` with fixed sample data, so no real account or key is ever used.
/// `-CloudnsUITestScreen onboarding|login` resets the app to the signed-out screens instead.
enum DemoMode {
    static let launchArgument = "-CloudnsDemoMode"
    static let screenArgument = "-CloudnsUITestScreen"
    /// Reserved example address (RFC 2606); not a real account.
    static let email = "demo@example.com"
    /// Placeholder sent in the auth header while the stub answers locally; never reaches the network.
    static let placeholderKey = "demo-mode-placeholder"

    nonisolated static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    nonisolated static var requestedScreen: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: screenArgument), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }

    /// Seeds `UserDefaults` before any manager reads it. Call first thing in `App.init`.
    static func prepareIfNeeded() {
        let defaults = UserDefaults.standard
        if let screen = requestedScreen {
            defaults.set(true, forKey: AppStorageKey.hasRunBeforeAppInstallation)
            defaults.set(screen != "onboarding", forKey: AppStorageKey.hasSeenOnboarding)
            defaults.set(false, forKey: AppStorageKey.isLoggedIn)
            defaults.set("", forKey: AppStorageKey.activeAccountEmail)
            defaults.set(false, forKey: AppStorageKey.isAppLockEnabled)
            return
        }
        guard isEnabled else { return }
        defaults.set(true, forKey: AppStorageKey.hasRunBeforeAppInstallation)
        defaults.set(true, forKey: AppStorageKey.hasSeenOnboarding)
        defaults.set(true, forKey: AppStorageKey.isLoggedIn)
        defaults.set(email, forKey: AppStorageKey.activeAccountEmail)
        defaults.set(false, forKey: AppStorageKey.isAppLockEnabled)
    }
}

// MARK: - Local stub for api.cloudflare.com

/// Answers Cloudflare API requests with sample data while demo mode is on.
final class DemoURLProtocol: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool {
        DemoMode.isEnabled && request.url?.host?.lowercased() == "api.cloudflare.com"
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (status, body) = DemoFixtures.response(method: request.httpMethod ?? "GET", url: url)
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - Fixtures

enum DemoFixtures {
    static let accountId = "a0000000000000000000000000000001"

    private struct DemoZone {
        let id: String
        let name: String
        let status: String
        let plan: String
        let planName: String
    }

    private static let zones: [DemoZone] = [
        DemoZone(id: "d0000000000000000000000000000001", name: "example.com", status: "active", plan: "pro", planName: "Pro Website"),
        DemoZone(id: "d0000000000000000000000000000002", name: "demo-blog.net", status: "active", plan: "free", planName: "Free Website"),
        DemoZone(id: "d0000000000000000000000000000003", name: "api-demo.dev", status: "active", plan: "business", planName: "Business Website"),
        DemoZone(id: "d0000000000000000000000000000004", name: "shop-demo.io", status: "pending", plan: "free", planName: "Free Website"),
        // Boundary fixtures: a long domain on Enterprise, and a plan the app
        // cannot map (lite) so the unknown-plan state is exercised, never Free.
        DemoZone(
            id: "d0000000000000000000000000000005",
            name: "very-long-subdomain-name-for-layout-testing.example-enterprise.com",
            status: "active", plan: "enterprise", planName: "Enterprise Website"
        ),
        DemoZone(id: "d0000000000000000000000000000006", name: "unknown-plan.example.org", status: "active", plan: "lite", planName: "Lite Website")
    ]

    static func response(method: String, url: URL) -> (Int, Data) {
        var path = url.path
        if let range = path.range(of: "/client/v4/") { path = String(path[range.upperBound...]) }
        let parts = path.split(separator: "/").map(String.init)

        if method.uppercased() != "GET" {
            if parts.last == "graphql" { return ok(raw: #"{"data":{"viewer":{"zones":[],"accounts":[]}},"errors":null}"#) }
            return envelope(result: "{}")
        }
        switch parts.first {
        case "user": return envelope(result: #"{"id":"u0000000000000000000000000000001","email":"\#(DemoMode.email)"}"#)
        case "accounts": return accountsResponse(parts)
        case "zones": return zonesResponse(parts, query: url.query ?? "")
        default: return list([])
        }
    }

    // MARK: Accounts

    private static func accountsResponse(_ parts: [String]) -> (Int, Data) {
        if parts.count == 1 {
            return list([#"{"id":"\#(accountId)","name":"Demo Account"}"#])
        }
        let tail = Array(parts.dropFirst(2))
        if let nested = accountDetailResponse(tail) { return nested }
        switch tail.joined(separator: "/") {
        case "": return envelope(result: #"{"id":"\#(accountId)","name":"Demo Account"}"#)
        case "queues":
            return list([
                #"{"queue_id":"q1","queue_name":"email-jobs","created_on":"2025-09-01T00:00:00Z","modified_on":"2026-12-01T00:00:00Z","settings":{"delivery_delay":0,"message_retention_period":345600,"delivery_paused":false}}"#,
                #"{"queue_id":"q2","queue_name":"image-tasks","created_on":"2025-10-15T00:00:00Z","modified_on":"2026-11-20T00:00:00Z","settings":{"delivery_delay":30,"message_retention_period":86400,"delivery_paused":true}}"#
            ])
        case "workers/durable_objects/namespaces":
            return list([#"{"id":"do1","name":"api-gateway_RateLimiter","script":"api-gateway","class":"RateLimiter"}"#])
        case "hyperdrive/configs":
            return list([#"{"id":"hd1","name":"app-postgres","origin":{"host":"db.example.com","port":5432,"database":"app","user":"app_user","scheme":"postgres"},"caching":{"disabled":false,"max_age":60,"stale_while_revalidate":15},"created_on":"2025-11-01T00:00:00Z","modified_on":"2026-12-01T00:00:00Z"}"#])
        case "ai-gateway/gateways":
            return list([#"{"id":"main-gateway","name":"main-gateway","collect_logs":true,"created_on":"2025-12-01T00:00:00Z"}"#])
        case "gateway/rules":
            return list([
                #"{"id":"gr1","name":"Block malware","action":"block","enabled":true,"filters":["dns"],"traffic":"any(dns.security_category[*] in {80})","precedence":1000,"description":"Block known malware domains","created_at":"2025-10-01T00:00:00Z"}"#,
                #"{"id":"gr2","name":"Allow office SaaS","action":"allow","enabled":false,"filters":["http"],"traffic":"http.request.host in {\"app.example.com\"}","precedence":2000,"created_at":"2025-11-01T00:00:00Z"}"#
            ])
        case "rulesets/phases/http_request_redirect/entrypoint":
            // Account Bulk Redirect entry point: one rule enabling the demo list.
            return envelope(result: #"{"id":"brs1","name":"default","kind":"root","phase":"http_request_redirect","rules":[{"id":"br1","expression":"http.request.full_uri in $legacy_paths","description":"Enable legacy_paths","action":"redirect","enabled":true,"action_parameters":{"from_list":{"name":"legacy_paths","key":"http.request.full_uri"}}}]}"#)
        case "rules/lists":
            return list([#"{"id":"rl1","name":"legacy_paths","description":"Old blog URLs","kind":"redirect","count":2,"created_on":"2025-08-01T00:00:00Z","modified_on":"2026-12-01T00:00:00Z"}"#])
        case "alerting/v3/available_alerts":
            return envelope(result: #"{"SSL/TLS":[{"type":"universal_ssl_event_type","display_name":"Universal SSL Alert","description":"Alerts when a Universal SSL certificate is issued, renewed or fails validation."}],"Origin Monitoring":[{"type":"real_origin_monitoring","display_name":"Passive Origin Monitoring","description":"Alerts when Cloudflare cannot reach your origin."}]}"#)
        case "alerting/v3/policies":
            return list([#"{"id":"ap1","name":"SSL expiring","description":"Notify before certificates expire","enabled":true,"alert_type":"universal_ssl_event_type","created":"2025-09-01T00:00:00Z","modified":"2026-12-01T00:00:00Z","mechanisms":{"email":[{"id":"\#(DemoMode.email)"}]},"filters":{}}"#])
        case "audit_logs":
            return list([
                #"{"id":"al1","actor":{"id":"u1","email":"\#(DemoMode.email)","type":"user","ip":"192.0.2.1"},"action":{"type":"rec_set","result":true},"when":"2026-12-24T08:30:00Z","resource":{"type":"DNS_record","id":"r0"},"zone":{"id":"d0000000000000000000000000000001","name":"example.com"},"interface":"API"}"#,
                #"{"id":"al2","actor":{"id":"u1","email":"\#(DemoMode.email)","type":"user","ip":"192.0.2.1"},"action":{"type":"change_setting","result":true},"when":"2026-12-23T12:00:00Z","resource":{"type":"zone_setting","id":"security_level"},"zone":{"id":"d0000000000000000000000000000001","name":"example.com"},"interface":"UI"}"#
            ])
        case "challenges/widgets":
            return list([#"{"sitekey":"0x4AAAAAAADemoSiteKey","name":"Login form","mode":"managed","domains":["example.com"],"created_on":"2025-07-01T00:00:00Z","modified_on":"2026-12-01T00:00:00Z"}"#])
        case "load_balancers/pools":
            return list([#"{"id":"pool1","name":"primary-origins","enabled":true,"description":"Main data centre","minimum_origins":1,"monitor":"mon1","origins":[{"name":"origin-1","address":"192.0.2.20","enabled":true,"weight":1},{"name":"origin-2","address":"192.0.2.21","enabled":true,"weight":0.5}]}"#])
        case "load_balancers/monitors":
            return list([#"{"id":"mon1","type":"https","description":"HTTPS health","method":"GET","path":"/health","port":443,"retries":2,"timeout":5,"interval":60,"expected_codes":"200"}"#])
        case "workers/scripts":
            return list([
                worker("api-gateway", modified: "2026-12-22T10:00:00Z"),
                worker("image-resizer", modified: "2026-12-18T07:30:00Z"),
                worker("cron-cleanup", modified: "2026-11-30T03:00:00Z")
            ])
        case "pages/projects":
            return list([
                #"{"id":"p1","name":"docs-site","subdomain":"docs-site.pages.dev","domains":["docs.example.com"],"production_branch":"main","created_on":"2025-06-01T00:00:00Z"}"#,
                #"{"id":"p2","name":"landing","subdomain":"landing.pages.dev","domains":["example.com"],"production_branch":"main","created_on":"2025-08-12T00:00:00Z","latest_deployment":{"id":"d2","environment":"production","created_on":"2026-12-24T09:00:00Z","latest_stage":{"name":"build","status":"failure"}}}"#
            ])
        case "storage/kv/namespaces":
            return list([#"{"id":"k1","title":"SESSIONS"}"#, #"{"id":"k2","title":"FEATURE_FLAGS"}"#])
        case "r2/buckets":
            return envelope(result: #"{"buckets":[{"name":"assets","creation_date":"2025-05-01T00:00:00Z"},{"name":"backups","creation_date":"2025-09-09T00:00:00Z"}]}"#)
        case "cfd_tunnel":
            return list([
                #"{"id":"c0f7a1d2-3b4e-4c5d-8e9f-0a1b2c3d4e51","name":"home-lab","status":"healthy","created_at":"2025-10-01T00:00:00Z","tunnel_type":"cfd_tunnel","remote_config":true}"#,
                #"{"id":"9e8d7c6b-5a49-4382-9170-6f5e4d3c2b12","name":"office-nas","status":"down","created_at":"2025-11-12T00:00:00Z","tunnel_type":"cfd_tunnel","remote_config":true}"#
            ])
        case "access/apps":
            return list([
                #"{"id":"aa1","name":"Admin Panel","domain":"admin.example.com","type":"self_hosted","created_at":"2025-10-02T00:00:00Z"}"#,
                #"{"id":"aa2","name":"Grafana","domain":"grafana.example.com","type":"self_hosted","created_at":"2025-11-20T00:00:00Z"}"#
            ])
        case "members":
            return list([
                #"{"id":"m1","status":"accepted","user":{"email":"\#(DemoMode.email)","first_name":"Demo","last_name":"Owner","two_factor_authentication_enabled":true},"roles":[{"id":"r1","name":"Super Administrator - All Privileges","description":"Can edit any Cloudflare setting"}]}"#,
                #"{"id":"m2","status":"pending","user":{"email":"ops@example.com"},"#
                    + #""roles":[{"id":"r2","name":"Administrator Read Only"}]}"#,
                #"{"id":"m3","status":"accepted","user":{"email":"a.very.long.email.address.for.layout.testing@subdomain.example-company.com","#
                    + #""first_name":"Long","last_name":"Address"},"roles":[{"id":"r2","name":"Administrator Read Only"}]}"#
            ])
        case "registrar/domains":
            return list([#"{"name":"example.com","auto_renew":true,"locked":true,"privacy":true,"expires_at":"2027-08-01T00:00:00Z","current_registrar":"Cloudflare","last_known_status":"registrationActive"}"#])
        case "email/routing/addresses":
            return list([#"{"id":"ad1","tag":"ad1","email":"me@example.net","verified":"2025-06-01T00:00:00Z","created":"2025-06-01T00:00:00Z"}"#])
        case "ai/models/search":
            return list([
                #"{"id":"m1","name":"@cf/meta/llama-3.1-8b-instruct","description":"Multilingual instruction-tuned text generation model.","task":{"id":"t1","name":"Text Generation"}}"#,
                #"{"id":"m2","name":"@cf/baai/bge-base-en-v1.5","description":"Text embeddings for search and retrieval.","task":{"id":"t2","name":"Text Embeddings"}}"#,
                #"{"id":"m3","name":"@cf/openai/whisper","description":"Automatic speech recognition.","task":{"id":"t3","name":"Automatic Speech Recognition"}}"#
            ])
        case "d1/database":
            return list([#"{"uuid":"db1","name":"app-db","version":"production","num_tables":6,"file_size":524288,"created_at":"2025-07-01T00:00:00Z"}"#])
        default:
            return list([])
        }
    }

    /// Detail endpoints below a listed account resource (`workers/scripts/<name>/secrets`, ...).
    private static func accountDetailResponse(_ tail: [String]) -> (Int, Data)? {
        // Split "<collection>/<id>/<rest...>" for the collections that have detail endpoints.
        let collections = ["workers/scripts", "access/apps", "cfd_tunnel", "pages/projects", "rules/lists",
                           "ai-gateway/gateways", "storage/kv/namespaces", "r2/buckets"]
        let joined = tail.joined(separator: "/")
        guard let key = collections.first(where: { joined.hasPrefix($0 + "/") }) else { return nil }
        let depth = key.split(separator: "/").count
        guard tail.count > depth else { return nil }
        let itemId = tail[depth]
        let rest = Array(tail.dropFirst(depth + 1))
        switch (key, rest.first) {
        case ("workers/scripts", "schedules"):
            return envelope(result: #"{"schedules":[{"cron":"*/30 * * * *","created_on":"2025-11-01T00:00:00Z"}]}"#)
        case ("workers/scripts", "settings"):
            return envelope(result: #"{"bindings":[{"name":"SESSIONS","type":"kv_namespace","namespace_id":"k1"},{"name":"ASSETS","type":"r2_bucket","bucket_name":"assets"},{"name":"ENV","type":"plain_text","text":"production"},{"name":"API_TOKEN","type":"secret_text"}]}"#)
        case ("r2/buckets", "domains") where rest.count >= 2 && rest[1] == "managed":
            return envelope(result: #"{"bucketId":"assets","domain":"pub-0a1b2c3d4e5f.r2.dev","enabled":false}"#)
        case ("r2/buckets", "cors"):
            return envelope(result: #"{"rules":[{"id":"cdn","allowed":{"origins":["https://example.com"],"methods":["GET","HEAD"]},"maxAgeSeconds":3600}]}"#)
        case ("workers/scripts", "secrets"):
            return list([#"{"name":"API_TOKEN","type":"secret_text"}"#, #"{"name":"SIGNING_KEY","type":"secret_text"}"#])
        case ("access/apps", "policies"):
            return list([#"{"id":"pol1","name":"Team members","decision":"allow","precedence":1,"created_at":"2025-10-02T00:00:00Z"}"#])
        case ("access/apps", nil):
            return envelope(result: #"{"id":"\#(itemId)","name":"Admin Panel","domain":"admin.example.com","type":"self_hosted","session_duration":"24h","created_at":"2025-10-02T00:00:00Z"}"#)
        case ("cfd_tunnel", "connections"):
            return list([#"{"id":"conn1","arch":"linux_amd64","version":"2025.11.1","run_at":"2026-12-20T00:00:00Z"}"#])
        case ("pages/projects", "domains"):
            return list([#"{"name":"docs.example.com","status":"active","ssl_status":"active","verification_status":"active","created_on":"2025-06-02T00:00:00Z"}"#])
        case ("rules/lists", "items"):
            return list([
                #"{"id":"it1","redirect":{"source_url":"example.com/blog/old-post","target_url":"https://example.com/posts/new-post","status_code":301,"preserve_query_string":true}}"#,
                #"{"id":"it2","redirect":{"source_url":"example.com/feed","target_url":"https://example.com/rss.xml","status_code":302}}"#
            ])
        case ("ai-gateway/gateways", nil):
            return envelope(result: #"{"id":"\#(itemId)","name":"\#(itemId)","collect_logs":true,"cache_ttl":300,"rate_limiting_limit":100,"rate_limiting_interval":60,"created_on":"2025-12-01T00:00:00Z"}"#)
        case ("storage/kv/namespaces", "values"):
            // The live API returns the stored value as-is (no JSON envelope).
            return ok(raw: #"{"user":"demo","theme":"dark","expires":"2027-01-01T00:00:00Z"}"#)
        case ("storage/kv/namespaces", "keys"):
            return list([#"{"name":"session:4f2a"}"#, #"{"name":"session:9c1d","expiration":1830000000}"#, #"{"name":"flags:beta"}"#])
        case ("r2/buckets", "objects"):
            return list([
                #"{"key":"images/logo.png","size":48213,"etag":"a1b2","uploaded":"2026-12-01T00:00:00Z","storage_class":"Standard"}"#,
                #"{"key":"backups/2026-12-24.tar.gz","size":73400320,"etag":"c3d4","uploaded":"2026-12-24T03:00:00Z","storage_class":"Standard"}"#
            ])
        default:
            return nil
        }
    }

    private static func worker(_ name: String, modified: String) -> String {
        #"{"id":"\#(name)","modified_on":"\#(modified)","created_on":"2025-04-01T00:00:00Z","usage_model":"standard"}"#
    }

    // MARK: Zones

    private static func zonesResponse(_ parts: [String], query: String) -> (Int, Data) {
        if parts.count == 1 {
            let filtered = query.contains("status=pending") ? zones.filter { $0.status == "pending" } : zones
            return list(filtered.map(zoneJSON))
        }
        guard let zone = zones.first(where: { $0.id == parts[1] }) else {
            return (404, Data(#"{"success":false,"errors":[{"code":1001,"message":"Not found"}],"result":null}"#.utf8))
        }
        let tail = Array(parts.dropFirst(2))
        switch tail.first {
        case nil: return envelope(result: zoneJSON(zone))
        case "subscription":
            // Matches the live API: a Free zone also answers 200 with `rate_plan.id = "free"` (checked 2026-12-25).
            return envelope(result: #"{"rate_plan":{"id":"\#(zone.plan)","public_name":"\#(zone.planName)"}}"#)
        case "settings":
            if tail.count == 1 { return list(settingNames.map { settingJSON($0, plan: zone.plan) }) }
            return envelope(result: settingJSON(tail[1], plan: zone.plan))
        case "dns_records":
            // Export answers BIND zone-file text, not the JSON envelope.
            if tail.count >= 2, tail[1] == "export" {
                return ok(raw: "$ORIGIN \(zone.name).\n$TTL 3600\n@ IN A 203.0.113.10\nwww IN CNAME \(zone.name).\n")
            }
            // Pending zone: the empty state.
            return zone.status == "pending" ? list([]) : list(dnsRecords(zone.name))
        case "custom_hostnames", "logpush":
            return boundaryResponse(tail: tail, zone: zone)
        case "dnssec":
            return envelope(result: #"{"status":"active","flags":257,"algorithm":"13","key_type":"ECDSAP256SHA256","digest_type":"2","digest_algorithm":"SHA256","digest":"3B2E5D0F8A6C41D79E0B5A2C7F1D4E6A8B9C0D1E2F3A4B5C6D7E8F9A0B1C2D3E","ds":"\#(zone.name). 3600 IN DS 2371 13 2 3B2E5D0F8A6C41D79E0B5A2C7F1D4E6A8B9C0D1E2F3A4B5C6D7E8F9A0B1C2D3E","key_tag":2371,"public_key":"mdsswUyr3DPW132mOi8V9xESWE8jTo0dxCjjnopKl+GqJxpVXckHAeF+KkxLbxILfDLUT0rAK9iUzy1L53eKGQ==","modified_on":"2026-12-01T00:00:00Z"}"#)
        case "rulesets":
            if tail.count >= 4, tail[1] == "phases" { return envelope(result: entrypoint(phase: tail[2])) }
            if tail.count == 2 {
                return envelope(result: #"{"id":"\#(tail[1])","name":"Managed ruleset","kind":"managed","phase":"http_request_firewall_managed","rules":[]}"#)
            }
            return list([
                #"{"id":"efb7b8c949ac4650a09736fc376e9aee","name":"Cloudflare Managed Ruleset","kind":"managed","phase":"http_request_firewall_managed"}"#,
                #"{"id":"4814384a9e5d4991b9815dcfc25d2f1f","name":"Cloudflare OWASP Core Ruleset","kind":"managed","phase":"http_request_firewall_managed"}"#
            ])
        case "email":
            guard tail.count >= 2, tail[1] == "routing" else { return list([]) }
            if tail.count == 2 {
                return envelope(result: #"{"id":"er-\#(zone.id)","tag":"er-\#(zone.id)","name":"\#(zone.name)","enabled":true,"status":"ready"}"#)
            }
            if tail[2] == "rules" {
                if tail.count >= 4, tail[3] == "catch_all" {
                    return envelope(result: #"{"id":"ca1","tag":"ca1","name":"","enabled":false,"matchers":[{"type":"all"}],"actions":[{"type":"drop"}]}"#)
                }
                return list([
                    #"{"id":"rr1","tag":"rr1","name":"Support inbox","enabled":true,"priority":0,"matchers":[{"type":"literal","field":"to","value":"hello@\#(zone.name)"}],"actions":[{"type":"forward","value":["me@example.net"]}]}"#,
                    #"{"id":"rr2","tag":"rr2","name":"Billing","enabled":false,"priority":1,"matchers":[{"type":"literal","field":"to","value":"billing@\#(zone.name)"}],"actions":[{"type":"forward","value":["me@example.net"]}]}"#
                ])
            }
            return list([])
        case "load_balancers":
            return list([#"{"id":"lb1","name":"www.\#(zone.name)","enabled":true,"ttl":30,"proxied":true,"default_pools":["pool1"],"fallback_pool":"pool1","steering_policy":"off","session_affinity":"none"}"#])
        case "snippets":
            if tail.count >= 2, tail[1] == "snippet_rules" {
                return list([#"{"id":"sr1","snippet_name":"add_headers","expression":"http.host eq \"\#(zone.name)\"","description":"Security headers","enabled":true}"#])
            }
            if tail.count == 1 { return list([#"{"snippet_name":"add_headers","created_on":"2026-11-01T00:00:00Z","modified_on":"2026-12-01T00:00:00Z"}"#]) }
            return list([])
        case "firewall":
            guard tail.count >= 3, tail[1] == "access_rules" else { return list([]) }
            return list([
                #"{"id":"ip1","mode":"block","notes":"Scanner","configuration":{"target":"ip","value":"203.0.113.9"},"created_on":"2026-12-01T00:00:00Z"}"#,
                #"{"id":"ip2","mode":"managed_challenge","notes":"","configuration":{"target":"country","value":"T1"},"created_on":"2026-11-01T00:00:00Z"}"#
            ])
        case "healthchecks":
            return list([#"{"id":"hc1","name":"origin-https","address":"origin.\#(zone.name)","type":"HTTPS","status":"healthy","suspended":false,"description":"Main origin","interval":60,"modified_on":"2026-12-01T00:00:00Z"}"#])
        case "cache":
            // Cache settings such as Smart Tiered Cache are single setting objects, not lists.
            guard tail.count >= 2 else { return list([]) }
            let isOn = tail[1] == "tiered_cache_smart_topology_enable"
            return envelope(result: #"{"id":"\#(tail[1])","value":"\#(isOn ? "on" : "off")","editable":true,"modified_on":"2026-12-01T00:00:00Z"}"#)
        case "ssl":
            guard tail.count >= 2, tail[1] == "certificate_packs" else { return list([]) }
            // demo-blog.net shows the "expires soon" state on the dashboard.
            let expiry = zone.name == "demo-blog.net"
                ? ISO8601DateFormatter().string(from: Date().addingTimeInterval(5 * 86_400))
                : "2027-03-01T00:00:00Z"
            return list([#"{"id":"cp-\#(zone.id)","type":"universal","hosts":["\#(zone.name)","*.\#(zone.name)"],"status":"active","validation_method":"txt","certificates":[{"id":"c-\#(zone.id)","hosts":["\#(zone.name)"],"issuer":"Google Trust Services","signature":"ECDSAWithSHA256","status":"active","expires_on":"\#(expiry)"}]}"#])
        default:
            return list([])
        }
    }

    /// Boundary states: SaaS not enabled on Free (1404), a hostname on other
    /// plans, and a refused Logpush read for the error state.
}

extension DemoFixtures {
    private static func boundaryResponse(tail: [String], zone: DemoZone) -> (Int, Data) {
        if tail.first == "logpush" {
            let body = #"{"success":false,"errors":[{"code":10000,"message":"Authentication error"}],"result":null}"#
            return (403, Data(body.utf8))
        }
        if zone.plan == "free" {
            let body = #"{"success":false,"errors":[{"code":1404,"message":"No quota has been allocated"}],"result":null}"#
            return (403, Data(body.utf8))
        }
        if tail.count >= 2, tail[1] == "quota" {
            return envelope(result: #"{"allocated":100,"used":1,"exceeded":false,"hard_cap":50000}"#)
        }
        if tail.count >= 2, tail[1] == "fallback_origin" {
            return envelope(result: #"{"origin":"origin.\#(zone.name)","status":"active"}"#)
        }
        let item = #"{"id":"ch1","hostname":"customers.example.net","status":"active","#
            + #""ssl":{"status":"active","method":"http","type":"dv"},"custom_origin_server":"origin.\#(zone.name)"}"#
        return list([item])
    }

    /// Phase entry point rulesets for the WAF, rate limiting and managed rules screens.
    private static func entrypoint(phase: String) -> String {
        let rules: String
        switch phase {
        case "http_request_firewall_custom":
            rules = [
                #"{"id":"w1","action":"block","expression":"(ip.geoip.country eq \"T1\")","description":"Block Tor exit nodes","enabled":true}"#,
                #"{"id":"w2","action":"managed_challenge","expression":"(http.request.uri.path contains \"/wp-login.php\")","description":"Challenge WordPress login","enabled":true}"#,
                #"{"id":"w3","action":"skip","expression":"(ip.src eq 192.0.2.10)","description":"Allow office IP","enabled":false,"action_parameters":{"ruleset":"current"}}"#
            ].joined(separator: ",")
        case "http_ratelimit":
            rules = #"{"id":"rl1","action":"block","expression":"(http.request.uri.path wildcard \"/api/*\")","description":"API burst limit","enabled":true,"ratelimit":{"characteristics":["cf.colo.id","ip.src"],"period":60,"requests_per_period":100,"mitigation_timeout":600}}"#
        case "http_request_firewall_managed":
            rules = [
                #"{"id":"mr1","action":"execute","expression":"true","description":"Cloudflare Managed Ruleset","enabled":true,"action_parameters":{"id":"efb7b8c949ac4650a09736fc376e9aee"}}"#,
                #"{"id":"mr2","action":"execute","expression":"true","description":"Cloudflare OWASP Core Ruleset","enabled":false,"action_parameters":{"id":"4814384a9e5d4991b9815dcfc25d2f1f"}}"#
            ].joined(separator: ",")
        default:
            rules = ""
        }
        return #"{"id":"ep-\#(phase)","name":"default","kind":"zone","phase":"\#(phase)","rules":[\#(rules)]}"#
    }

    private static func zoneJSON(_ zone: DemoZone) -> String {
        """
        {"id":"\(zone.id)","name":"\(zone.name)","status":"\(zone.status)","paused":false,"type":"full","development_mode":0,\
        "name_servers":["ada.ns.cloudflare.com","bob.ns.cloudflare.com"],\
        "plan":{"id":"\(zone.plan)","name":"\(zone.planName)","legacy_id":"\(zone.plan)"},\
        "account":{"id":"\(accountId)","name":"Demo Account"},\
        "created_on":"2025-03-01T08:00:00Z","modified_on":"2026-12-20T08:00:00Z","activated_on":"2025-03-01T09:00:00Z"}
        """
    }

    private static let settingNames = [
        "ssl", "always_use_https", "min_tls_version", "tls_1_3", "automatic_https_rewrites", "security_level",
        "browser_cache_ttl", "cache_level", "development_mode", "rocket_loader", "polish", "webp", "http2", "http3",
        "0rtt", "ipv6", "websockets", "early_hints", "brotli", "always_online", "email_obfuscation", "hotlink_protection",
        "h2_prioritization", "origin_error_page_pass_thru"
    ]

    private static func settingJSON(_ name: String, plan: String) -> String {
        let value: String
        switch name {
        case "ssl": value = #""full""#
        case "min_tls_version": value = #""1.2""#
        case "security_level": value = #""medium""#
        case "browser_cache_ttl": value = "14400"
        case "cache_level": value = #""aggressive""#
        case "development_mode", "rocket_loader", "polish", "webp", "0rtt",
             "h2_prioritization", "origin_error_page_pass_thru": value = #""off""#
        default: value = #""on""#
        }
        // Plan gating, as the live API reports it: Polish/WebP and Enhanced HTTP/2
        // Prioritization need a paid plan; Origin Error Page Pass-thru is
        // Enterprise-only. `editable: false` is what locks the row in the UI, and
        // it wins over the feature catalog, so the Enterprise case must not come
        // back editable on Pro/Business demo zones.
        let paidOnly = ["polish", "webp", "h2_prioritization", "origin_error_page_pass_thru"].contains(name)
        let enterpriseOnly = name == "origin_error_page_pass_thru"
        let editable = !(paidOnly && plan == "free") && !(enterpriseOnly && plan != "enterprise")
        return #"{"id":"\#(name)","value":\#(value),"editable":\#(editable),"modified_on":"2026-12-01T00:00:00Z"}"#
    }

    private static func dnsRecords(_ zone: String) -> [String] {
        let rows: [(String, String, String, Bool)] = [
            ("A", zone, "192.0.2.10", true),
            ("AAAA", zone, "2001:db8::10", true),
            ("CNAME", "www.\(zone)", zone, true),
            ("CNAME", "docs.\(zone)", "docs-site.pages.dev", true),
            ("A", "vpn.\(zone)", "198.51.100.7", false),
            ("MX", zone, "mx1.example.net", false),
            ("TXT", zone, "v=spf1 include:_spf.example.net ~all", false),
            ("TXT", "_dmarc.\(zone)", "v=DMARC1; p=quarantine", false),
            ("TXT", "long-verification-record.\(zone)", "cloudflare-verify=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", false),
            ("CNAME", "a-very-long-subdomain-name-for-layout-testing.\(zone)", "target.example.net", true)
        ] + (1 ... 24).map { ("A", "host-\($0).\(zone)", "192.0.2.\($0)", false) }
        return rows.enumerated().map { index, row in
            let priority = row.0 == "MX" ? #","priority":10"# : ""
            let proxiable = ["A", "AAAA", "CNAME"].contains(row.0)
            return #"{"id":"r\#(index)","type":"\#(row.0)","name":"\#(row.1)","content":"\#(row.2)","proxiable":\#(proxiable),"proxied":\#(row.3),"ttl":1\#(priority),"modified_on":"2026-12-10T00:00:00Z"}"#
        }
    }

    // MARK: Envelopes

    private static func list(_ items: [String]) -> (Int, Data) {
        let info = #"{"page":1,"per_page":50,"total_pages":1,"count":\#(items.count),"total_count":\#(items.count)}"#
        return ok(raw: #"{"success":true,"errors":[],"messages":[],"result":[\#(items.joined(separator: ","))],"result_info":\#(info)}"#)
    }

    private static func envelope(result: String) -> (Int, Data) {
        ok(raw: #"{"success":true,"errors":[],"messages":[],"result":\#(result)}"#)
    }

    private static func ok(raw: String) -> (Int, Data) { (200, Data(raw.utf8)) }
}
#endif
