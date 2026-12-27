//
//  RefineTests.swift
//  CloudnsTests
//
//  Theme contrast, live-account fixes (write test on gun.xx.kg and read-only check, 2026-12-25).
//

@testable import Cloudns
import Foundation
import Testing

// MARK: - Theme contrast

@Suite("Theme Contrast Tests")
struct ThemeContrastTests {
    private let presets = AppThemeColor.allCases.filter { $0 != .custom }

    @Test("Every preset reaches 4.5:1 in light and dark mode")
    func testPresetsReadable() throws {
        #expect(presets.count == 9)
        for preset in presets {
            let pair = try #require(preset.presetPalette, "\(preset) has no palette")
            let light = ColorContrast.ratio(pair.light, ColorContrast.lightGroupedBackground)
            let dark = ColorContrast.ratio(pair.dark, ColorContrast.darkCardBackground)
            #expect(light >= ColorContrast.minimumTextRatio, "\(preset) light \(pair.light.hex) = \(light)")
            #expect(dark >= ColorContrast.minimumTextRatio, "\(preset) dark \(pair.dark.hex) = \(dark)")
            // Also on plain white cells / the darkest grouped background.
            #expect(ColorContrast.ratio(pair.light, .white) >= ColorContrast.minimumTextRatio)
        }
    }

    @Test("Text on a filled accent picks white or black and passes")
    func testOnAccent() throws {
        for preset in presets {
            let pair = try #require(preset.presetPalette)
            for fill in [pair.light, pair.dark] {
                let foreground = ColorContrast.foreground(on: fill)
                #expect(ColorContrast.ratio(foreground, fill) >= ColorContrast.minimumTextRatio, "\(preset) on \(fill.hex)")
            }
        }
    }

    @Test("Badge text stays readable on its own tinted fill")
    func testBadgeText() throws {
        for preset in presets {
            let pair = try #require(preset.presetPalette)
            for (color, background) in [(pair.light, ColorContrast.lightGroupedBackground), (pair.dark, ColorContrast.darkCardBackground)] {
                let text = ColorContrast.badgeText(color, over: background)
                let fill = ColorContrast.mix(background, color, amount: ColorContrast.badgeFillOpacity)
                #expect(ColorContrast.ratio(text, fill) >= ColorContrast.minimumTextRatio, "\(preset) badge \(text.hex)")
            }
        }
    }

    @Test("Status tones are fixed and readable")
    func testStatusTones() throws {
        for tone in [StatusTone.success, .warning, .error] {
            let pair = try #require(tone.palette)
            let lightText = ColorContrast.badgeText(pair.light, over: ColorContrast.lightGroupedBackground)
            let darkText = ColorContrast.badgeText(pair.dark, over: ColorContrast.darkCardBackground)
            #expect(ColorContrast.ratio(lightText, ColorContrast.lightGroupedBackground) >= ColorContrast.minimumTextRatio)
            #expect(ColorContrast.ratio(darkText, ColorContrast.darkCardBackground) >= ColorContrast.minimumTextRatio)
        }
    }

    @Test("Custom colors are adjusted until readable")
    func testCustomAdjustment() throws {
        // Very light yellow and very dark navy: unreadable as-is in one of the two modes.
        for hex in ["#FFF5A0", "#0A1030", "#F38020", "#00FF00"] {
            let raw = try #require(RGBColor(hex: hex))
            let palette = ThemeManager.readablePalette(for: raw)
            #expect(ColorContrast.ratio(palette.light, ColorContrast.lightGroupedBackground) >= ColorContrast.minimumTextRatio, "\(hex) light")
            #expect(ColorContrast.ratio(palette.dark, ColorContrast.darkCardBackground) >= ColorContrast.minimumTextRatio, "\(hex) dark")
        }
        // Already readable colors are left alone.
        let blue = try #require(RGBColor(hex: "#0169DE"))
        #expect(ColorContrast.readable(blue, on: ColorContrast.lightGroupedBackground) == blue)
    }

    @Test("Hex parsing round-trips")
    func testHex() {
        #expect(RGBColor(hex: "#B35004")?.hex == "#B35004")
        #expect(RGBColor(hex: "zzz") == nil)
    }
}

// MARK: - Write-test findings (Free zone)

@Suite("Free Zone Write Test Fixes")
struct FreeZoneWriteFixTests {
    @Test("SRV name composes service and protocol")
    func testSRVCompose() {
        #expect(SRVRecordName.compose(service: "_sip", proto: "_tcp", name: "host") == "_sip._tcp.host")
        #expect(SRVRecordName.compose(service: "sip", proto: "tcp", name: "@") == "_sip._tcp")
        #expect(SRVRecordName.compose(service: "_sip", proto: "_tcp", name: "") == "_sip._tcp")
        #expect(SRVRecordName.compose(service: "_sip", proto: "_tcp", name: "_sip._tcp.host") == "_sip._tcp.host")
        #expect(SRVRecordName.compose(service: "", proto: "", name: "host") == "host")
    }

    @Test("SRV name splits back for editing")
    func testSRVSplit() {
        let full = SRVRecordName.split("_sip._tcp.host.example.com")
        #expect(full.service == "_sip")
        #expect(full.proto == "_tcp")
        #expect(full.host == "host.example.com")
        let apex = SRVRecordName.split("_xmpp._udp")
        #expect(apex.host == "@")
        let plain = SRVRecordName.split("www.example.com")
        #expect(plain.service == nil)
        #expect(plain.host == "www.example.com")
    }

    @Test("Free rate limiting offers only Block")
    func testRateLimitActions() {
        #expect(RateLimitRules.allowedActions(tier: .free) == ["block"])
        #expect(RateLimitRules.allowedActions(tier: .pro).contains("managed_challenge"))
        #expect(RateLimitRules.usesDuration(action: "block", tier: .free))
    }

    @Test("Block duration must be zero or at least the period")
    func testRateLimitTimeouts() {
        #expect(RateLimitRules.isValid(timeout: 0, period: 60))
        #expect(RateLimitRules.isValid(timeout: 60, period: 60))
        #expect(!RateLimitRules.isValid(timeout: 10, period: 60))
        #expect(RateLimitRules.validTimeouts([10, 60, 600, 3600], period: 60) == [60, 600, 3600])
        #expect(RateLimitRules.normalizedTimeout(10, period: 60, options: [10, 60, 600]) == 60)
        #expect(RateLimitRules.normalizedTimeout(600, period: 60, options: [10, 60, 600]) == 600)
        #expect(RateLimitRules.normalizedTimeout(10, period: 120, options: [10, 60]) == 120)
    }

    @Test("Plan errors seen on the Free zone are recognised")
    func testPlanErrors() {
        #expect(PlanErrorTranslator.isPlanRestriction("firewallaccessrules.api.not_entitled.country_block (Code 10016)"))
        #expect(PlanErrorTranslator.isPlanRestriction("health checks disabled for zone: validation failed (Code 1002)"))
        #expect(PlanErrorTranslator.isPlanRestriction("exceeded maximum number of rules in the phase (Code 50001)"))
        #expect(PlanErrorTranslator.isPlanRestriction("DNS record has 1 tags, exceeding the quota of 0. (Code 9300)"))
        #expect(!PlanErrorTranslator.isPlanRestriction("Invalid request body (Code 1002)"))
        #expect(!PlanErrorTranslator.isPlanRestriction("Record not found (Code 81044)"))
        #expect(PlanErrorTranslator.errorCode(in: "x (Code 81044)") == 81044)
    }

    @Test("Regex operator detection ignores string literals")
    func testRegexDetection() {
        #expect(RuleExpressionRegex.usesRegex(#"http.request.uri.path matches "^/api""#))
        #expect(RuleExpressionRegex.usesRegex(#"(http.host ~ "a.*")"#))
        #expect(!RuleExpressionRegex.usesRegex(#"http.request.uri.path contains "matches""#))
        #expect(!RuleExpressionRegex.usesRegex(#"http.host eq "example.com""#))
    }
}

// MARK: - Read-only live account findings

@Suite("Live Account Read Fixes")
struct LiveAccountReadFixTests {
    private func cloudflareError(code: Int, message: String) -> APIError {
        let json = #"{"success":false,"errors":[{"code":\#(code),"message":"\#(message)"}],"messages":[],"result":null}"#
        return APIError.fromCloudflareResponse(data: Data(json.utf8), statusCode: 404)
    }

    @Test("R2 bucket without CORS (10059) is an empty list, not an error")
    func testCORSNotConfigured() {
        let error = cloudflareError(code: 10059, message: "The CORS configuration does not exist.")
        #expect(error.cloudflareCode == 10059)
        #expect(APIError.hasCloudflareCode(error, in: R2Service.corsNotConfiguredCodes))
        #expect(!APIError.hasCloudflareCode(cloudflareError(code: 10000, message: "Authentication error"), in: R2Service.corsNotConfiguredCodes))
    }

    @Test("Zone without snippet rules (10003) is an empty list")
    func testSnippetRulesMissing() {
        let error = cloudflareError(code: 10003, message: "could not find entrypoint ruleset in the http_request_snippets phase")
        #expect(APIError.hasCloudflareCode(error, in: SnippetService.noEntrypointCodes))
    }

    @Test("Result.catching keeps sibling requests independent")
    func testResultCatching() async {
        let ok = await Result.catching { 42 }
        let bad = await Result<Int, Error>.catching { throw APIError.invalidResponse }
        #expect(ok.value == 42)
        #expect(bad.value == nil)
        #expect(bad.failure != nil)
    }

    @Test("A failed setting read is remembered and cleared on success")
    @MainActor
    func testSettingReadStatus() {
        let status = ZoneSettingReadStatus()
        status.record(zoneId: "z", settingId: "tls_1_3", succeeded: false)
        #expect(status.didFail("tls_1_3", zoneId: "z"))
        #expect(!status.didFail("ssl", zoneId: "z"))
        #expect(!status.didFail("tls_1_3", zoneId: "other"))
        status.record(zoneId: "z", settingId: "tls_1_3", succeeded: true)
        #expect(!status.didFail("tls_1_3", zoneId: "z"))
    }

    @Test("A group where every read failed throws instead of showing defaults")
    func testRequireAny() {
        let setting = ZoneSetting(id: "ssl", value: .string("strict"))
        #expect(throws: APIError.self) { try ZoneSettingReader.requireAny([nil, nil]) }
        #expect(throws: Never.self) { try ZoneSettingReader.requireAny([nil, setting]) }
    }

    @Test("TLS 1.3 zrt is on with 0-RTT and is kept on write")
    func testTLS13ZeroRTT() {
        #expect(TLS13Mode(apiValue: "zrt") == .zeroRTT)
        #expect(TLS13Mode(apiValue: "zrt").isEnabled)
        #expect(TLS13Mode(apiValue: "on") == .on)
        #expect(TLS13Mode(apiValue: "off") == .off)
        #expect(TLS13Mode(apiValue: nil) == .off)
        #expect(TLS13Mode.target(enabling: true, previous: .off, keepZeroRTT: true) == .zeroRTT)
        #expect(TLS13Mode.target(enabling: true, previous: .off, keepZeroRTT: false) == .on)
        #expect(TLS13Mode.target(enabling: false, previous: .zeroRTT, keepZeroRTT: true) == .off)
        #expect(TLS13Mode.zeroRTT.rawValue == "zrt")
    }

    @Test("Smart Tiered Cache uses the smart topology endpoint")
    func testSmartTieredCachePath() {
        #expect(SpeedSettingsService.smartTieredCachePath("z1") == "zones/z1/cache/tiered_cache_smart_topology_enable")
        #expect(CloudflareFeatureCatalog.feature(forSetting: "tiered_cache_smart_topology_enable") == .tieredCacheSmartTopology)
    }

    @Test("Email rules are wrangler-managed by source, read-only without an owner tag")
    func testEmailRoutingSource() throws {
        let json = #"{"id":"r1","name":"","enabled":false,"matchers":[{"type":"all"}],"actions":[{"type":"worker","value":["w"]}],"source":"api"}"#
        let apiRule = try JSONDecoder().decode(EmailRoutingRule.self, from: Data(json.utf8))
        #expect(!apiRule.isWranglerManaged)
        #expect(apiRule.isEditable)
        let wrangler = EmailRoutingRule(id: "r2", source: "wrangler")
        #expect(wrangler.isWranglerManaged)
        #expect(!wrangler.isEditable)
        let owned = EmailRoutingRule(id: "r3", source: "wrangler", ownerWorkerTag: "tag")
        #expect(owned.isEditable)
    }
}
