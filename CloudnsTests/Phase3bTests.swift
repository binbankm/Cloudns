@testable import Cloudns
import Foundation
import Testing

// MARK: - Phase 3b: account-scoped zone lists, wrangler email rules

@Suite("Zone List Account Filter Tests")
struct ZoneListAccountFilterTests {
    private let accounts = [
        Account(id: "a1", name: "Personal"),
        Account(id: "a2", name: "Work")
    ]

    @Test("Single account lists every zone without a filter")
    func singleAccountNoFilter() {
        #expect(CloudflareAccountSelection.filterAccountId(for: [accounts[0]], storedId: "a1") == nil)
        #expect(CloudflareAccountSelection.filterAccountId(for: [], storedId: nil) == nil)
    }

    @Test("Several accounts filter by the selected account, or the first one")
    func multipleAccountsFilter() {
        #expect(CloudflareAccountSelection.filterAccountId(for: accounts, storedId: "a2") == "a2")
        #expect(CloudflareAccountSelection.filterAccountId(for: accounts, storedId: nil) == "a1")
        #expect(CloudflareAccountSelection.filterAccountId(for: accounts, storedId: "gone") == "a1")
    }
}

@Suite("Email Routing Wrangler Rule Tests")
struct EmailRoutingWranglerRuleTests {
    @Test("Wrangler rule keeps source and owner Worker tag on update")
    func wranglerPayload() {
        let rule = EmailRoutingRule(
            id: "w1",
            matchers: [.init(type: "literal", field: "to", value: "bot@example.com")],
            actions: [.init(type: "worker", value: ["mail-bot"])],
            source: "wrangler",
            ownerWorkerTag: "abc123"
        )
        #expect(rule.isWranglerManaged)
        #expect(rule.isEditable)
        let body = EmailRoutingRuleEdit.payload(rule: rule, matchAddress: "bot@example.com", destination: nil, enabled: false)
        #expect(body["source"] as? String == "wrangler")
        #expect(body["owner_worker_tag"] as? String == "abc123")
    }

    @Test("Wrangler rule without owner tag is read-only; API rules send no source")
    func readOnlyWithoutOwner() {
        let orphan = EmailRoutingRule(id: "w2", source: "wrangler", ownerWorkerTag: nil)
        #expect(!orphan.isEditable)
        let apiRule = EmailRoutingRule(
            id: "a1",
            matchers: [.init(type: "literal", field: "to", value: "hi@example.com")],
            actions: [.init(type: "forward", value: ["me@example.net"])],
            source: "api"
        )
        #expect(apiRule.isEditable)
        let body = EmailRoutingRuleEdit.payload(rule: apiRule, matchAddress: "hi@example.com", destination: "me@example.net", enabled: true)
        #expect(body["source"] == nil)
        #expect(body["owner_worker_tag"] == nil)
    }

    @Test("Decodes source and owner_worker_tag from the API")
    func decodesSource() throws {
        let json = #"{"id":"r","matchers":[],"actions":[],"source":"wrangler","owner_worker_tag":"t1"}"#
        let rule = try JSONDecoder().decode(EmailRoutingRule.self, from: Data(json.utf8))
        #expect(rule.source == "wrangler")
        #expect(rule.ownerWorkerTag == "t1")
    }
}

// MARK: - Phase 3b: P2-9 edit payloads

@Suite("Load Balancer Edit Tests")
struct LoadBalancerEditTests {
    @Test("PATCH payload omits fields that were not set")
    func patchOmitsNil() throws {
        let data = try JSONEncoder().encode(LoadBalancerUpdate(enabled: false))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object.keys.sorted() == ["enabled"])
    }

    @Test("Pool names allow only letters, digits, hyphens and underscores")
    func poolNameValidation() {
        #expect(LBEditValidation.isValidPoolName("primary-cluster_1"))
        #expect(!LBEditValidation.isValidPoolName("bad name"))
        #expect(!LBEditValidation.isValidPoolName(""))
    }

    @Test("Origin drafts drop blank rows, clamp weight and keep Host header overrides")
    func originDrafts() {
        let header = ["Host": ["origin.example.com"]]
        let drafts = [
            LBOriginDraft(name: "", address: "192.0.2.1", weight: 3, header: header),
            LBOriginDraft(name: "empty", address: "  ")
        ]
        let origins = LBEditValidation.origins(from: drafts)
        #expect(origins.count == 1)
        #expect(origins[0].name == "192.0.2.1")
        #expect(origins[0].weight == 1)
        #expect(origins[0].header == header)
    }

    @Test("Monitor port is required for TCP, UDP and SMTP only")
    func monitorPortRule() {
        #expect(LBEditValidation.monitorRequiresPort("tcp"))
        #expect(LBEditValidation.monitorRequiresPort("smtp"))
        #expect(!LBEditValidation.monitorRequiresPort("https"))
        #expect(LBEditValidation.isHTTPMonitor("http"))
        #expect(!LBEditValidation.isHTTPMonitor("icmp_ping"))
    }
}

@Suite("Access Edit Tests")
struct AccessEditTests {
    @Test("Known selectors round-trip, unknown ones are kept verbatim")
    func ruleRoundTrip() {
        let email = JSONValue.object(["email": .object(["email": .string("a@b.com")])])
        let group = JSONValue.object(["group": .object(["id": .string("g1")])])
        #expect(AccessRuleDraft(json: email).kind == .email)
        #expect(AccessRuleDraft(json: email).json == email)
        let other = AccessRuleDraft(json: group)
        #expect(other.kind == .other)
        #expect(other.json == group)
        #expect(AccessRuleDraft(kind: .country, value: "us").json == .object(["geo": .object(["country_code": .string("US")])]))
        #expect(AccessRuleDraft(kind: .email, value: " ").json == nil)
    }

    @Test("Policy payload keeps writable extras and drops read-only fields")
    func policyPayload() {
        let raw = JSONValue.object([
            "id": .string("p1"),
            "created_at": .string("2026-01-01"),
            "name": .string("Team"),
            "decision": .string("allow"),
            "approval_required": .bool(true),
            "include": .array([.object(["everyone": .object([:])])])
        ])
        var draft = AccessPolicyDraft(raw: raw)
        draft.name = "Team 2"
        let body = draft.payload().objectValue ?? [:]
        #expect(body["id"] == nil)
        #expect(body["created_at"] == nil)
        #expect(body["approval_required"] == .bool(true))
        #expect(body["name"] == .string("Team 2"))
        #expect(body["include"]?.arrayValue?.count == 1)
        #expect(draft.isValid)
    }

    @Test("App payload links policies by id and carries a renamed domain into destinations")
    func appPayload() {
        let raw = JSONValue.object([
            "id": .string("app1"),
            "aud": .string("aud"),
            "name": .string("Old"),
            "domain": .string("old.example.com"),
            "type": .string("self_hosted"),
            "policies": .array([.object(["id": .string("p1"), "precedence": .number(1), "name": .string("x"), "decision": .string("allow")])]),
            "destinations": .array([.object(["type": .string("public"), "uri": .string("old.example.com")])])
        ])
        let body = AccessAppEditPayload.build(raw: raw, name: "New", domain: "new.example.com", sessionDuration: "12h", appLauncherVisible: false).objectValue ?? [:]
        #expect(body["id"] == nil)
        #expect(body["aud"] == nil)
        #expect(body["type"] == .string("self_hosted"))
        #expect(body["policies"] == .array([.object(["id": .string("p1"), "precedence": .number(1)])]))
        #expect(body["destinations"]?.arrayValue?.first?["uri"] == .string("new.example.com"))
        #expect(body["session_duration"] == .string("12h"))
    }
}

@Suite("Developer Edit Draft Tests")
struct DeveloperEditDraftTests {
    @Test("AI Gateway payload keeps required and untouched fields, drops read-only ones")
    func aiGatewayPayload() {
        let raw = JSONValue.object([
            "id": .string("gw"),
            "created_at": .string("x"),
            "collect_logs": .bool(true),
            "cache_ttl": .number(0),
            "cache_invalidate_on_update": .bool(false),
            "rate_limiting_interval": .number(0),
            "rate_limiting_limit": .number(0),
            "authentication": .bool(true),
            "dlp": .object(["enabled": .bool(true)])
        ])
        var draft = AIGatewayEditDraft(raw: raw)
        #expect(draft.authenticationLocked)
        draft.authentication = false
        draft.cacheTTL = 300
        let body = draft.payload().objectValue ?? [:]
        #expect(body["id"] == nil)
        #expect(body["created_at"] == nil)
        #expect(body["dlp"] == .object(["enabled": .bool(true)]))
        #expect(body["cache_ttl"] == .number(300))
        #expect(body["authentication"] == .bool(true))
        for key in ["cache_invalidate_on_update", "cache_ttl", "collect_logs", "rate_limiting_interval", "rate_limiting_limit"] {
            #expect(body[key] != nil)
        }
    }

    @Test("Hyperdrive PATCH only sends what changed; host always travels with port")
    func hyperdrivePatch() {
        let config = HyperdriveConfig(
            id: "h1",
            name: "db",
            origin: HyperdriveOrigin(host: "db.example.com", port: 5432, database: "app", user: "u", scheme: "postgres"),
            caching: HyperdriveCaching(disabled: false, maxAge: 60, staleWhileRevalidate: 15)
        )
        var draft = HyperdriveEditDraft(config: config)
        #expect(draft.payload() == .object([:]))
        draft.host = "db2.example.com"
        draft.newPassword = "secret"
        let body = draft.payload().objectValue ?? [:]
        let origin = body["origin"]?.objectValue ?? [:]
        #expect(origin["host"] == .string("db2.example.com"))
        #expect(origin["port"] == .number(5432))
        #expect(origin["password"] == .string("secret"))
        #expect(origin["user"] == nil)
        #expect(body["name"] == nil)
        #expect(body["caching"] == nil)
        draft.port = "99999"
        #expect(!draft.isValid)
    }
}

// MARK: - Phase rules (Origin / Configuration / Compression / Custom Errors)

@Suite("Phase rule drafts")
struct PhaseRuleDraftTests {
    @Test("Origin draft: port only is allowed, host overrides flagged as Enterprise")
    func originDraft() {
        var draft = OriginRuleDraft()
        #expect(draft.validationError != nil)
        draft.originPort = "8080"
        #expect(draft.validationError == nil)
        #expect(!draft.usesEnterpriseOverride)
        #expect((draft.parameters()["origin"] as? [String: Any])?["port"] as? Int == 8080)
        draft.originPort = "70000"
        #expect(draft.validationError != nil)
        draft.originPort = ""
        draft.hostHeader = "app.example.com"
        #expect(draft.usesEnterpriseOverride)
        #expect(draft.parameters()["host_header"] as? String == "app.example.com")
        let parsed = OriginRuleDraft(parameters: ["origin": ["host": "a.example.com", "port": 8443], "sni": ["value": "s.example.com"]])
        #expect(parsed.originHost == "a.example.com" && parsed.originPort == "8443" && parsed.sniValue == "s.example.com")
        #expect(CloudflareFeatureCatalog.isBlocked(.originRulesHostOverride, tier: .business))
        #expect(!CloudflareFeatureCatalog.isBlocked(.originRules, tier: .free))
    }

    @Test("Configuration draft keeps only chosen settings")
    func configDraft() {
        var draft = ConfigRuleDraft()
        #expect(draft.validationError != nil)
        draft.toggles["rocket_loader"] = .off
        draft.disabled.insert("disable_zaraz")
        draft.strings["ssl"] = "strict"
        draft.strings["polish"] = ""
        let parameters = draft.parameters()
        #expect(parameters["rocket_loader"] as? Bool == false)
        #expect(parameters["disable_zaraz"] as? Bool == true)
        #expect(parameters["ssl"] as? String == "strict")
        #expect(parameters["polish"] == nil)
        #expect(draft.settingCount == 3)
        let parsed = ConfigRuleDraft(parameters: ["bic": true, "security_level": "under_attack", "disable_rum": true])
        #expect(parsed.toggle("bic") == .on && parsed.strings["security_level"] == "under_attack" && parsed.disabled.contains("disable_rum"))
    }

    @Test("Compression draft: terminal algorithms must be last")
    func compressionDraft() {
        #expect(CompressionRuleDraft.isValid(["zstd", "brotli", "auto"]))
        #expect(!CompressionRuleDraft.isValid(["auto", "gzip"]))
        #expect(!CompressionRuleDraft.isValid([]))
        var draft = CompressionRuleDraft()
        #expect(draft.algorithmNames == ["zstd", "brotli", "gzip", "auto"])
        draft.mode = .disable
        #expect(draft.algorithmNames == ["none"])
        let parsed = CompressionRuleDraft(parameters: ["algorithms": [["name": "brotli"], ["name": "gzip"]]])
        #expect(parsed.mode == .custom && parsed.order == ["brotli", "gzip"] && !parsed.fallbackAuto)
        #expect(CompressionRuleDraft(parameters: ["algorithms": [["name": "default"]]]).mode == .defaultBehavior)
    }

    @Test("Custom error draft validation and plan gate")
    func customErrorDraft() {
        var draft = CustomErrorRuleDraft()
        #expect(draft.validationError != nil)
        draft.content = "<h1>Oops</h1>"
        draft.statusCode = "503"
        #expect(draft.validationError == nil)
        #expect(draft.parameters()["status_code"] as? Int == 503)
        draft.statusCode = "302"
        #expect(draft.validationError != nil)
        draft.statusCode = ""
        draft.content = String(repeating: "a", count: 10 * 1024 + 1)
        #expect(draft.validationError != nil)
        let asset = CustomErrorRuleDraft(parameters: ["asset_name": "maintenance", "content_type": "text/html"])
        #expect(asset.source == .asset && asset.parameters()["content"] == nil)
        #expect(CloudflareFeatureCatalog.isBlocked(.customErrorRules, tier: .free))
        #expect(CloudflareFeatureCatalog.quota(.customErrorRules, tier: .pro) == 25)
    }

    @Test("Edited rule keeps unmanaged action parameters")
    func editedRulePreservesKeys() throws {
        let json = """
        {"id":"r1","action":"set_config","expression":"true","enabled":true,"version":"3",
         "action_parameters":{"ssl":"full","autominify":{"css":true}}}
        """
        let rule = try JSONDecoder().decode(WAFRule.self, from: Data(json.utf8))
        let body = try PhaseRulePayload.editedRule(original: rule, kind: .configuration, expression: "true",
                                                   description: "Name", parameters: ["ssl": "strict"])
        let parameters = body["action_parameters"] as? [String: Any]
        #expect(parameters?["ssl"] as? String == "strict")
        #expect(parameters?["autominify"] != nil)
        #expect(body["version"] == nil)
        #expect(body["description"] as? String == "Name")
    }
}

// MARK: - Phase 3b item 4: DNS settings, custom certificates, R2 domains & lifecycle

@Suite("Zone DNS settings and certificate drafts")
struct ZoneDNSAndCertificateDraftTests {
    private let sample: JSONValue = .object([
        "flatten_all_cnames": .bool(false),
        "multi_provider": .bool(false),
        "ns_ttl": .number(86_400),
        "zone_mode": .string("standard"),
        "nameservers": .object(["type": .string("cloudflare.standard")]),
        "soa": .object([
            "expire": .number(604_800), "min_ttl": .number(1800), "mname": .string("kristina.ns.cloudflare.com"),
            "refresh": .number(10_000), "retry": .number(2400), "rname": .string("admin.example.com"), "ttl": .number(3600)
        ])
    ])

    @Test("Unchanged DNS settings produce no PATCH body; changes send only changed keys")
    func dnsPatchBody() {
        let original = ZoneDNSSettingsDraft(json: sample)
        #expect(original.zoneMode == "standard" && original.nameserverType == "cloudflare.standard")
        var draft = original
        #expect(draft.patchBody(comparedTo: original) == nil)
        draft.nsTTL = 3600
        draft.soaRetry = 3000
        let body = draft.patchBody(comparedTo: original)
        #expect(body?["ns_ttl"]?.intValue == 3600)
        #expect(body?["soa"]?["retry"]?.intValue == 3000)
        #expect(body?["soa"]?["expire"] == nil)
        #expect(body?["flatten_all_cnames"] == nil)
        draft.soaMName = ""
        #expect(draft.patchBody(comparedTo: original)?["soa"]?["mname"] == .null)
    }

    @Test("DNS settings ranges follow the API reference")
    func dnsValidation() {
        var draft = ZoneDNSSettingsDraft(json: sample)
        #expect(draft.validationError == nil)
        draft.nsTTL = 29
        #expect(draft.validationError != nil)
        draft.nsTTL = 30
        draft.soaExpire = 2_419_201
        #expect(draft.validationError != nil)
        draft.soaExpire = 86_400
        draft.soaRefresh = 599
        #expect(draft.validationError != nil)
        #expect(CloudflareFeatureCatalog.isBlocked(.dnsFlattenAllCNAMEs, tier: .free))
        #expect(!CloudflareFeatureCatalog.isBlocked(.dnsFlattenAllCNAMEs, tier: .pro))
    }

    @Test("Custom certificate upload needs PEM certificate and key; Free/Pro blocked")
    func customCertificateDraft() {
        var draft = CustomCertificateUploadDraft()
        #expect(draft.validationError != nil)
        draft.certificate = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----"
        #expect(draft.validationError != nil)
        draft.privateKey = "-----BEGIN PRIVATE KEY-----\nMIIE\n-----END PRIVATE KEY-----"
        #expect(draft.validationError == nil)
        #expect(draft.payload["type"] == "sni_custom")
        #expect(draft.payload["bundle_method"] == "ubiquitous")
        #expect(CloudflareFeatureCatalog.isBlocked(.customCertificates, tier: .pro))
        #expect(!CloudflareFeatureCatalog.isBlocked(.customCertificates, tier: .business))
    }
}

@Suite("R2 lifecycle and custom domain drafts")
struct R2LifecycleDraftTests {
    @Test("Lifecycle rule round-trips age conditions and keeps unknown keys")
    func lifecycleRoundTrip() {
        let json: JSONValue = .object([
            "id": .string("expire-logs"),
            "enabled": .bool(true),
            "conditions": .object(["prefix": .string("logs/")]),
            "deleteObjectsTransition": .object(["condition": .object(["type": .string("Age"), "maxAge": .number(2_592_000)])]),
            "futureField": .string("keep")
        ])
        var rule = R2LifecycleRuleDraft(json: json)
        #expect(rule.deleteAfterDays == 30 && rule.prefix == "logs/")
        rule.infrequentAccessAfterDays = 7
        rule.deleteAfterDays = nil
        let out = rule.json
        #expect(out["futureField"]?.stringValue == "keep")
        #expect(out["deleteObjectsTransition"] == nil)
        let transition = out["storageClassTransitions"]?.arrayValue?.first
        #expect(transition?["storageClass"]?.stringValue == "InfrequentAccess")
        #expect(transition?["condition"]?["maxAge"]?.intValue == 7 * 86_400)
    }

    @Test("Date-based delete conditions are kept untouched")
    func lifecycleDateCondition() {
        let json: JSONValue = .object([
            "id": .string("cutoff"), "enabled": .bool(true), "conditions": .object(["prefix": .string("")]),
            "deleteObjectsTransition": .object(["condition": .object(["type": .string("Date"), "date": .string("2027-01-01T00:00:00Z")])])
        ])
        let rule = R2LifecycleRuleDraft(json: json)
        #expect(rule.deleteAfterDays == nil && rule.hasDateCondition)
        #expect(rule.validationError == nil)
        #expect(rule.json["deleteObjectsTransition"]?["condition"]?["type"]?.stringValue == "Date")
    }

    @Test("Lifecycle validation")
    func lifecycleValidation() {
        var rule = R2LifecycleRuleDraft()
        #expect(rule.validationError != nil)
        rule.id = "r1"
        #expect(rule.validationError != nil)
        rule.deleteAfterDays = 30
        #expect(rule.validationError == nil)
        rule.infrequentAccessAfterDays = 30
        #expect(rule.validationError != nil)
        rule.infrequentAccessAfterDays = 10
        #expect(rule.validationError == nil)
        #expect(R2LifecyclePayload.body(rules: [rule])["rules"]?.arrayValue?.count == 1)
    }

    @Test("Custom domain hostname and body")
    func customDomainDraft() {
        var draft = R2CustomDomainDraft()
        #expect(draft.validationError != nil)
        draft.zoneId = "z1"
        draft.zoneName = "example.com"
        #expect(draft.hostname == "example.com")
        draft.subdomain = " files. "
        #expect(draft.hostname == "files.example.com")
        #expect(draft.validationError == nil)
        #expect(draft.createBody["zoneId"] as? String == "z1")
        #expect(draft.createBody["domain"] as? String == "files.example.com")
        draft.subdomain = "a b"
        #expect(draft.validationError != nil)
    }
}

// MARK: - Phase 3b item 5: Registrar, members, Health Checks, client-side security

private func decodeJSON(_ text: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
}

@Suite("Registrar and account member models")
struct AccountManagementModelTests {
    @Test("Registrar domain parses flags and update bodies carry one field")
    func registrarDomain() throws {
        let json = try decodeJSON(#"{"name":"example.com","auto_renew":true,"locked":false,"privacy":true,"expires_at":"2030-01-01T00:00:00Z","name_servers":["a.ns.cloudflare.com"]}"#)
        let domain = try #require(RegistrarDomain(json: json))
        #expect(domain.autoRenew && !domain.locked && domain.privacy)
        #expect(domain.nameservers == ["a.ns.cloudflare.com"])
        #expect((domain.daysUntilExpiry() ?? 0) > 0)
        #expect(RegistrarDomainSetting.locked.body(true) == .object(["locked": .bool(true)]))
        #expect(RegistrarDomain(json: try decodeJSON(#"{"auto_renew":true}"#)) == nil)
    }

    @Test("Members parse roles; policy-only members are not role-editable")
    func members() throws {
        let roleMember = try #require(AccountMember(json: try decodeJSON(#"{"id":"m1","status":"accepted","user":{"email":"a@b.com","first_name":"Ann"},"roles":[{"id":"r1","name":"Administrator"}]}"#)))
        #expect(roleMember.displayName == "Ann")
        #expect(roleMember.roleIds == ["r1"])
        #expect(!roleMember.usesPoliciesOnly)
        let policyMember = try #require(AccountMember(json: try decodeJSON(#"{"id":"m2","status":"pending","email":"c@d.com","policies":[{"id":"p1"}]}"#)))
        #expect(policyMember.usesPoliciesOnly)
        #expect(policyMember.isPending)
        #expect(policyMember.displayName == "c@d.com")
    }

    @Test("Invite and roles payloads validate input")
    func payloads() throws {
        #expect(AccountMemberPayload.isValidEmail("user@example.com"))
        #expect(!AccountMemberPayload.isValidEmail("user@example"))
        #expect(!AccountMemberPayload.isValidEmail("a b@example.com"))
        #expect(AccountMemberPayload.inviteBody(email: "user@example.com", roleIds: []) == nil)
        let body = try #require(AccountMemberPayload.inviteBody(email: " user@example.com ", roleIds: ["r2", "r1"]))
        #expect(body["email"]?.stringValue == "user@example.com")
        #expect(body["roles"] == .array([.string("r1"), .string("r2")]))
        #expect(body["status"]?.stringValue == "pending")

        let role = try #require(AccountRole(json: try decodeJSON(#"{"id":"r1","name":"Admin","description":"d","permissions":{}}"#)))
        let update = try #require(AccountMemberPayload.rolesBody(selected: ["r1"], available: [role]))
        #expect(update["roles"]?.arrayValue?.first == role.raw)
        #expect(AccountMemberPayload.rolesBody(selected: ["missing"], available: [role]) == nil)
    }
}

@Suite("Health Check drafts and client-side security")
struct ZoneMonitoringModelTests {
    @Test("Health Check plan gating follows the official table")
    func healthCheckPlans() {
        #expect(CloudflareFeatureCatalog.isBlocked(.healthChecks, tier: .free))
        #expect(CloudflareFeatureCatalog.quota(.healthChecks, tier: .pro) == 10)
        #expect(CloudflareFeatureCatalog.quota(.healthChecks, tier: .business) == 50)
        #expect(CloudflareFeatureCatalog.isBlocked(.healthCheckAllRegions, tier: .pro))
        #expect(!CloudflareFeatureCatalog.isBlocked(.healthCheckAllRegions, tier: .business))
        #expect(!CloudflareFeatureCatalog.isBlocked(.pageShieldScripts, tier: .free))
        #expect(CloudflareFeatureCatalog.isBlocked(.pageShieldCookies, tier: .pro))
        #expect(CloudflareFeatureCatalog.status(.pageShieldPolicies, tier: .enterprise) == .requiresAddOn)
    }

    @Test("Draft validation and expected code parsing")
    func draftValidation() {
        #expect(HealthCheckDraft.parseCodes("200, 2xx") == ["200", "2xx"])
        #expect(HealthCheckDraft.parseCodes("20") == nil)
        #expect(HealthCheckDraft.parseCodes("abc") == nil)
        #expect(HealthCheckDraft.isValidName("server-1_a"))
        #expect(!HealthCheckDraft.isValidName("server 1"))
        var draft = HealthCheckDraft()
        draft.name = "origin"
        draft.address = "example.com"
        #expect(draft.validationError(allRegionsBlocked: false) == nil)
        draft.port = "70000"
        #expect(draft.validationError(allRegionsBlocked: false) != nil)
        draft.port = ""
        draft.regions = [HealthCheckDraft.allRegions]
        #expect(draft.validationError(allRegionsBlocked: true) != nil)
        #expect(draft.validationError(allRegionsBlocked: false) == nil)
    }

    @Test("Draft round-trips an API health check and builds HTTP / TCP bodies")
    func draftBody() throws {
        let json = try decodeJSON(#"{"id":"h1","name":"web","address":"1.2.3.4","type":"HTTPS","status":"unhealthy","suspended":false,"failure_reason":"timeout","interval":120,"check_regions":["WEU"],"http_config":{"method":"HEAD","path":"/health","port":8443,"expected_codes":["200","3xx"]}}"#)
        let check = try #require(HealthCheck(json: json))
        #expect(check.failureReason == "timeout")
        var draft = HealthCheckDraft(check: check)
        #expect(draft.method == "HEAD" && draft.port == "8443" && draft.expectedCodes == "200, 3xx")
        let http = draft.body()
        #expect(http["http_config"]?["path"]?.stringValue == "/health")
        #expect(http["check_regions"] == .array([.string("WEU")]))
        #expect(http["tcp_config"] == nil)
        draft.type = "TCP"
        draft.regions = []
        let tcp = draft.body()
        #expect(tcp["http_config"] == nil)
        #expect(tcp["tcp_config"]?["port"]?.intValue == 8443)
        #expect(tcp["check_regions"] == .null)
    }

    @Test("Client-side security settings and resources parse")
    func pageShield() throws {
        var settings = PageShieldSettings(json: try decodeJSON(#"{"enabled":true,"use_cloudflare_reporting_endpoint":false}"#))
        #expect(settings.enabled && !settings.useCloudflareReportingEndpoint)
        settings.enabled = false
        #expect(settings.body["enabled"]?.boolValue == false)
        let script = try #require(PageShieldResource(json: try decodeJSON(#"{"id":"s1","url":"https://cdn.example.com/a.js","host":"cdn.example.com","url_reported_malicious":true,"malware_score":12,"first_page_url":"https://example.com/"}"#), kind: .scripts))
        #expect(script.isFlaggedMalicious)
        #expect(script.pageURLs == ["https://example.com/"])
        #expect(script.detail.contains { $0.key == "malware_score" && $0.value == "12" })
        let cookie = try #require(PageShieldResource(json: try decodeJSON(#"{"id":"c1","name":"session","secure_attribute":true}"#), kind: .cookies))
        #expect(cookie.title == "session")
        #expect(PageShieldResourceKind.connections.feature == .pageShieldConnections)
    }
}
