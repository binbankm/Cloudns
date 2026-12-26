#if DEBUG
import Foundation

// MARK: - Demo fixtures for the gap batch pages

/// Answers the GET requests of the gap batch pages (Workers routes, Authenticated Origin Pulls,
/// URL normalization, Managed Transforms, alert webhooks, queue consumers, Logpush, Access groups and
/// identity providers, Gateway lists, tunnel routes, Custom Hostnames, AI Gateway logs) with sample
/// data while demo mode is on. Registered in front of `DemoURLProtocol`, which handles everything else.
final class DemoGapURLProtocol: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool {
        guard DemoMode.isEnabled, request.url?.host?.lowercased() == "api.cloudflare.com",
              (request.httpMethod ?? "GET").uppercased() == "GET", let url = request.url else { return false }
        return DemoGapFixtures.result(for: url) != nil
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let body = DemoGapFixtures.result(for: url) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        if let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"]) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

enum DemoGapFixtures {
    /// The response body for a path below `zones/<id>/` or `accounts/<id>/` listed here, else `nil`.
    static func result(for url: URL) -> Data? {
        var path = url.path
        if let range = path.range(of: "/client/v4/") { path = String(path[range.upperBound...]) }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count > 2, ["zones", "accounts"].contains(parts[0]) else { return nil }
        let rest = parts.dropFirst(2).joined(separator: "/")
        // Queue ids are dynamic, so consumers match by shape instead of exact path.
        if parts.count == 5, parts[0] == "accounts", parts[2] == "queues", parts[4] == "consumers" {
            let items = queueConsumers
            let info = #"{"page":1,"per_page":50,"total_pages":1,"count":\#(items.count),"total_count":\#(items.count)}"#
            return envelope(result: "[" + items.joined(separator: ",") + "]", extra: #","result_info":\#(info)"#)
        }
        // Gateway ids are dynamic, so AI Gateway logs match by shape instead of exact path.
        if parts.count == 6, parts[0] == "accounts", parts[2] == "ai-gateway", parts[3] == "gateways", parts[5] == "logs" {
            let items = aiGatewayLogs
            let info = #"{"page":1,"per_page":50,"total_pages":1,"count":\#(items.count),"total_count":\#(items.count)}"#
            return envelope(result: "[" + items.joined(separator: ",") + "]", extra: #","result_info":\#(info)"#)
        }
        if let items = lists[rest] {
            let info = #"{"page":1,"per_page":50,"total_pages":1,"count":\#(items.count),"total_count":\#(items.count)}"#
            return envelope(result: "[" + items.joined(separator: ",") + "]", extra: #","result_info":\#(info)"#)
        }
        if let object = objects[rest] { return envelope(result: object) }
        return nil
    }

    private static func envelope(result: String, extra: String = "") -> Data {
        Data(#"{"success":true,"errors":[],"messages":[],"result":\#(result)\#(extra)}"#.utf8)
    }

    private static let queueConsumers: [String] = [
        #"{"consumer_id":"qc1","type":"worker","script_name":"email-worker","queue_name":"email-jobs","#
            + #""created_on":"2026-12-01T00:00:00Z","dead_letter_queue":"email-jobs-dlq","#
            + #""settings":{"batch_size":10,"max_retries":3,"retry_delay":0,"max_wait_time_ms":5000,"max_concurrency":null}}"#
    ]

    private static let aiGatewayLogs: [String] = [
        #"{"id":"log1","created_at":"2026-12-25T08:00:00Z","provider":"openai","model":"gpt-4o-mini","#
            + #""path":"/v1/chat/completions","success":true,"cached":false,"status_code":200,"#
            + #""tokens_in":120,"tokens_out":340,"cost":0.00042,"duration":820}"#,
        #"{"id":"log2","created_at":"2026-12-25T07:30:00Z","provider":"anthropic","model":"claude-sonnet","#
            + #""path":"/v1/messages","success":true,"cached":true,"status_code":200,"#
            + #""tokens_in":80,"tokens_out":210,"cost":0.0,"duration":12}"#
    ]

    private static let lists: [String: [String]] = [
        "alerting/v3/destinations/webhooks": [
            #"{"id":"wh1","name":"Ops alerts","url":"https://hooks.example.com/alerts","type":"generic","#
                + #""created_at":"2026-11-02T00:00:00Z","last_success":"2026-12-25T08:00:00Z"}"#,
            #"{"id":"wh2","name":"Team chat","url":"https://hooks.slack.com/services/T000/B000/xxxx","type":"slack","#
                + #""created_at":"2026-11-20T00:00:00Z"}"#
        ],
        "workers/routes": [
            #"{"id":"wr1","pattern":"example.com/api/*","script":"edge-router"}"#,
            #"{"id":"wr2","pattern":"*.example.com/images/*","script":"image-resizer"}"#,
            #"{"id":"wr3","pattern":"example.com/static/*"}"#
        ],
        "origin_tls_client_auth": [
            #"{"id":"oc1","issuer":"Example Internal CA","status":"active","expires_on":"2027-06-30T00:00:00Z","uploaded_on":"2026-11-02T00:00:00Z"}"#
        ],
        "origin_tls_client_auth/hostnames/certificates": [
            #"{"id":"hc1","issuer":"Example Internal CA","status":"active","expires_on":"2027-03-31T00:00:00Z","uploaded_on":"2026-12-01T00:00:00Z"}"#
        ],
        "logpush/jobs": [
            #"{"id":1001,"name":"HTTP logs to R2","dataset":"http_requests","#
                + #""destination_conf":"r2://logs-bucket/http?account-id=demo","enabled":true,"kind":"","#
                + #""output_options":{"field_names":["ClientIP","EdgeStartTimestamp","ClientRequestURI"],"#
                + #""output_type":"ndjson","timestamp_format":"rfc3339"},"error_message":"","#
                + #""last_complete":"2026-12-26T06:00:00Z","last_error":""}"#,
            #"{"id":1002,"name":"Firewall events to S3","dataset":"firewall_events","#
                + #""destination_conf":"s3://logs-bucket/firewall?region=us-east-1","enabled":true,"kind":"","#
                + #""error_message":"destination bucket is not writable","last_complete":"2026-12-25T22:15:00Z","#
                + #""last_error":"2026-12-26T06:05:00Z"}"#
        ],
        "access/groups": [
            #"{"id":"3f8a2c1e-7b4d-4e9a-8c5f-1a2b3c4d5e61","name":"Engineering","is_default":false,"#
                + #""include":[{"email_domain":{"domain":"example.com"}}],"exclude":[],"#
                + #""require":[{"geo":{"country_code":"US"}}]}"#,
            #"{"id":"3f8a2c1e-7b4d-4e9a-8c5f-1a2b3c4d5e62","name":"Everyone","is_default":true,"#
                + #""include":[{"everyone":{}}],"exclude":[],"require":[]}"#
        ],
        "access/identity_providers": [
            #"{"id":"5b6c7d8e-9f0a-4b1c-8d2e-3f4a5b6c7d81","name":"One-time PIN","type":"onetimepin","#
                + #""config":{},"read_only":true}"#,
            #"{"id":"5b6c7d8e-9f0a-4b1c-8d2e-3f4a5b6c7d82","name":"Company Google","type":"google","#
                + #""config":{"client_id":"demo-client-id","client_secret":"demo-client-secret"},"read_only":false}"#
        ],
        "gateway/lists": [
            #"{"id":"7d8e9f0a1b2c4d3e8f4a5b6c7d8e9f01","name":"Blocked domains","type":"DOMAIN","#
                + #""description":"Domains blocked by Gateway DNS policies","count":3,"#
                + #""items":[{"value":"malware.example","description":"","created_at":"2026-11-02T00:00:00Z"},"#
                + #"{"value":"phishing.example","description":"Reported by a user","created_at":"2026-11-20T00:00:00Z"},"#
                + #"{"value":"ads.example","description":"","created_at":"2026-12-01T00:00:00Z"}],"#
                + #""created_at":"2026-11-02T00:00:00Z","updated_at":"2026-12-01T00:00:00Z"}"#,
            #"{"id":"7d8e9f0a1b2c4d3e8f4a5b6c7d8e9f02","name":"Office IPs","type":"IP","description":"","count":2,"#
                + #""items":[{"value":"203.0.113.0/24","description":"Head office","created_at":"2026-11-05T00:00:00Z"},"#
                + #"{"value":"198.51.100.10/32","description":"","created_at":"2026-11-05T00:00:00Z"}],"#
                + #""created_at":"2026-11-05T00:00:00Z","updated_at":"2026-11-05T00:00:00Z"}"#
        ],
        "teamnet/routes": [
            #"{"id":"9f0a1b2c-3d4e-4f5a-8b6c-7d8e9f0a1b21","network":"10.0.0.0/24","#
                + #""tunnel_id":"c0f7a1d2-3b4e-4c5d-8e9f-0a1b2c3d4e51","tunnel_name":"home-lab","tun_type":"cfd_tunnel","#
                + #""virtual_network_id":"11111111-2222-4333-8444-555555555555","virtual_network_name":"default","#
                + #""comment":"Home LAN","created_at":"2026-11-02T00:00:00Z","deleted_at":null}"#,
            #"{"id":"9f0a1b2c-3d4e-4f5a-8b6c-7d8e9f0a1b22","network":"192.168.1.0/24","#
                + #""tunnel_id":"9e8d7c6b-5a49-4382-9170-6f5e4d3c2b12","tunnel_name":"office-nas","tun_type":"cfd_tunnel","#
                + #""virtual_network_id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","virtual_network_name":"lab","#
                + #""comment":"Office LAN","created_at":"2026-11-20T00:00:00Z","deleted_at":null}"#
        ],
        "teamnet/virtual_networks": [
            #"{"id":"11111111-2222-4333-8444-555555555555","name":"default","comment":"","#
                + #""is_default_network":true,"created_at":"2026-11-02T00:00:00Z","deleted_at":null}"#,
            #"{"id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","name":"lab","comment":"Overlapping lab ranges","#
                + #""is_default_network":false,"created_at":"2026-11-20T00:00:00Z","deleted_at":null}"#
        ],
        "custom_hostnames": [
            #"{"id":"ch1","hostname":"app.customer.com","status":"active","#
                + #""custom_origin_server":"origin.example.com","created_at":"2026-11-02T00:00:00Z","#
                + #""ssl":{"status":"active","method":"txt","type":"dv","bundle_method":"ubiquitous","wildcard":false}}"#,
            #"{"id":"ch2","hostname":"portal.partner.com","status":"pending","#
                + #""created_at":"2026-12-20T00:00:00Z","#
                + #""ssl":{"status":"pending_validation","method":"http","type":"dv","bundle_method":"optimal","wildcard":false},"#
                + #""ownership_verification":{"name":"_cf-custom-hostname.portal.partner.com","type":"txt","value":"demo-token"}}"#
        ]
    ]

    private static let objects: [String: String] = [
        "origin_tls_client_auth/settings": #"{"enabled":true}"#,
        "url_normalization": #"{"type":"cloudflare","scope":"incoming"}"#,
        "custom_hostnames/fallback_origin": #"{"origin":"fallback.example.com","status":"active"}"#,
        "custom_hostnames/quota": #"{"allocated":100,"used":2,"exceeded":false,"hard_cap":50000}"#,
        "managed_headers": #"{"managed_request_headers":["#
            + #"{"id":"add_bot_protection_headers","enabled":false,"has_conflict":false},"#
            + #"{"id":"add_client_certificate_headers","enabled":false,"has_conflict":false},"#
            + #"{"id":"add_visitor_location_headers","enabled":true,"has_conflict":false},"#
            + #"{"id":"add_true_client_ip_headers","enabled":true,"has_conflict":false},"#
            + #"{"id":"remove_visitor_ip_headers","enabled":false,"has_conflict":true,"#
            + #""conflicts_with":["add_true_client_ip_headers"]},"#
            + #"{"id":"add_waf_credential_check_status_header","enabled":false,"has_conflict":false},"#
            + #"{"id":"add_waf_content_scan_status_header","enabled":false,"has_conflict":false}],"#
            + #""managed_response_headers":[{"id":"add_security_headers","enabled":true,"has_conflict":false},"#
            + #"{"id":"remove_x-powered-by_header","enabled":false,"has_conflict":false}]}"#
    ]
}
#endif
