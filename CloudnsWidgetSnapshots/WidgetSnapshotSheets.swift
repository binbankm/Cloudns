import SwiftUI
import Testing
import UIKit

// MARK: - Widget snapshot sheets

//
// Renders every widget view at its Home Screen / Lock Screen size into contact sheets, so layout
// problems (truncation, overlap) can be checked without placing widgets on a device. The views are
// compiled straight from the CloudnsWidgets folder. iOS 17+ system content margins are applied around
// Home Screen sizes, as they are on a device. Text is not localized here (the test bundle has no
// main-bundle strings), so the sheets show English source text.
//
// Output: $SNAPSHOT_DIR (set TEST_RUNNER_SNAPSHOT_DIR for xcodebuild) or the temporary directory.

@MainActor
@Suite("Widget Snapshot Sheets")
struct WidgetSnapshotSheets {
    enum Sample: String, CaseIterable {
        case typical
        case stress
    }

    /// iPhone 16/17 Pro point sizes; Home Screen widgets get 16 pt system margins from iOS 17.
    enum Slot {
        case small
        case medium
        case rectangular
        case circular
        case inline

        var size: CGSize {
            switch self {
            case .small: return CGSize(width: 170, height: 170)
            case .medium: return CGSize(width: 364, height: 170)
            case .rectangular: return CGSize(width: 172, height: 76)
            case .circular: return CGSize(width: 76, height: 76)
            case .inline: return CGSize(width: 257, height: 26)
            }
        }

        var margin: CGFloat {
            switch self {
            case .small, .medium: return 16
            case .rectangular, .circular, .inline: return 0
            }
        }
    }

    /// The app's 12 languages.
    static let languages = ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "it", "pt-BR", "ru", "ar"]

    @Test("Render all widget sizes for each sample, appearance and text size")
    func renderSheets() throws {
        var written = 0
        for sample in Sample.allCases {
            for scheme in [ColorScheme.light, .dark] {
                for typeSize in [DynamicTypeSize.large, .xxxLarge] {
                    let name = "widgets-\(sample.rawValue)-\(scheme == .dark ? "dark" : "light")-\(typeSize == .large ? "default" : "xxxl")"
                    try write(sample: sample, language: "en", scheme: scheme, typeSize: typeSize, name: name)
                    written += 1
                }
            }
        }
        #expect(written == Sample.allCases.count * 4)
    }

    @Test("Render every language (typical data, light) and long data in the longest languages (dark)")
    func renderLanguages() throws {
        for language in Self.languages {
            try write(sample: .typical, language: language, scheme: .light, typeSize: .large, name: "lang-\(language)-typical")
        }
        for language in ["de", "ru", "fr", "zh-Hans", "ar"] {
            try write(sample: .stress, language: language, scheme: .dark, typeSize: .large, name: "lang-\(language)-stress")
        }
    }

    @Test("Render the theme colours: light orange (default) and dark mint")
    func renderThemes() throws {
        let mint = WidgetThemeSnapshot(light: "#067A75", dark: "#63E6E2")
        try write(sample: .typical, language: "en", scheme: .light, typeSize: .large, name: "theme-orange-light", theme: .standard)
        try write(sample: .typical, language: "en", scheme: .dark, typeSize: .large, name: "theme-mint-dark", theme: mint)
        try write(sample: .typical, language: "zh-Hans", scheme: .dark, typeSize: .large, name: "theme-mint-dark-zh-Hans", theme: mint)
    }

    private func write(
        sample: Sample,
        language: String,
        scheme: ColorScheme,
        typeSize: DynamicTypeSize,
        name: String,
        theme: WidgetThemeSnapshot = .standard
    ) throws {
        let folder = Self.outputFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sheet = sheet(sample: sample, language: language)
            .environment(\.widgetAccent, theme.color)
            .environment(\.locale, Locale(identifier: language))
            .environment(\.layoutDirection, Locale.Language(identifier: language).characterDirection == .rightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, typeSize)
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.uiImage, "\(name) did not render")
        let data = try #require(image.pngData())
        try data.write(to: folder.appendingPathComponent(name + ".png"))
    }

    // MARK: - Number formatting

    @Test("Compact numbers stay short", arguments: [
        (987, "987"), (12_345, "12.3K"), (124_600, "125K"), (987_654_321, "988M"), (1_234_567, "1.2M"), (5_400_000_000, "5.4B"),
    ])
    func compactNumbers(value: Int, expected: String) {
        #expect(WidgetNumberFormat.compact(value) == expected)
    }

    @Test("Byte sizes reach TB")
    func byteSizes() {
        #expect(WidgetNumberFormat.bytes(512) == "512 B")
        #expect(WidgetNumberFormat.bytes(2_450_000_000) == "2.3 GB")
        #expect(WidgetNumberFormat.bytes(9_876_543_210_987) == "9.0 TB")
    }

    @Test("Unknown values show a dash, never a made-up number")
    func missingValues() {
        let zone = ZoneWidgetSnapshot(id: "z", name: "example.com", status: "active", isProxied: true, lastUpdated: .distantPast)
        #expect(zone.formattedRequests == WidgetNumberFormat.missing)
        #expect(zone.formattedCachedRatio == WidgetNumberFormat.missing)
        let worker = WorkerWidgetSnapshot(id: "w", name: "api", lastUpdated: .distantPast)
        #expect(worker.formattedCpuTime == WidgetNumberFormat.missing)
        #expect(worker.formattedSuccessRate == WidgetNumberFormat.missing)
        let pages = PagesWidgetSnapshot(id: "p", name: "docs", latestStatus: "success", lastUpdated: .distantPast)
        #expect(pages.formattedBranch == WidgetNumberFormat.missing)
    }

    @Test("Lock Screen age is one short unit")
    func compactAge() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let english = Locale(identifier: "en_US")
        #expect(WidgetFreshness.compactAge(now.addingTimeInterval(-30), now: now, locale: english) == "1m")
        #expect(WidgetFreshness.compactAge(now.addingTimeInterval(-300), now: now, locale: english) == "5m")
        #expect(WidgetFreshness.compactAge(now.addingTimeInterval(-7200), now: now, locale: english) == "2h")
        #expect(WidgetFreshness.compactAge(now.addingTimeInterval(-3 * 86400), now: now, locale: english) == "3d")
    }

    @Test("Known values are formatted compactly")
    func knownValues() {
        let worker = WorkerWidgetSnapshot(id: "w", name: "api", cpuTimeMs: 2.34, successRate: 0.999, lastUpdated: .distantPast)
        #expect(worker.formattedCpuTime == "2.3ms")
        #expect(worker.formattedSuccessRate == "99.9%")
        #expect(WidgetNumberFormat.percent(0.845) == "84%")
    }

    // MARK: - Sheet

    private func sheet(sample: Sample, language: String) -> some View {
        let data = SampleData(sample)
        return VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: "Cloudns widgets · \(sample.rawValue) · \(language)")
                .font(.headline)
            row("Domain Analytics") {
                tile(.small) { ZoneSmallWidgetView(snapshot: data.zone, referenceDate: data.now) }
                tile(.medium) { ZoneMediumWidgetView(snapshot: data.zone, referenceDate: data.now) }
            }
            row("Domain Analytics · Lock Screen") {
                tile(.rectangular) { ZoneAccessoryRectangularView(snapshot: data.zone, referenceDate: data.now) }
                tile(.circular) { ZoneAccessoryCircularView(snapshot: data.zone) }
            }
            row("Workers") {
                tile(.small) { WorkerSmallWidgetView(snapshot: data.worker, referenceDate: data.now) }
                tile(.medium) { WorkerMediumWidgetView(snapshot: data.worker, referenceDate: data.now) }
            }
            row("Pages") {
                tile(.small) { PagesSmallWidgetView(snapshot: data.pages, referenceDate: data.now) }
                tile(.medium) { PagesMediumWidgetView(snapshot: data.pages, referenceDate: data.now) }
            }
            row("System Status") {
                tile(.small) { StatusSmallWidgetView(snapshot: data.status, referenceDate: data.now) }
                tile(.medium) { StatusMediumWidgetView(snapshot: data.status, referenceDate: data.now) }
                tile(.inline) { StatusAccessoryInlineView(snapshot: data.status) }
            }
            row("Needs Attention") {
                tile(.small) { AttentionWidgetView(snapshot: data.attention, referenceDate: data.now, visibleCount: 1) }
                tile(.medium) { AttentionWidgetView(snapshot: data.attention, referenceDate: data.now, visibleCount: 3) }
                tile(.small) { AttentionWidgetView(snapshot: data.attentionClear, referenceDate: data.now, visibleCount: 1) }
            }
            row("Quick Actions · Notices") {
                tile(.medium) { QuickActionsWidgetView() }
                tile(.small) { WidgetNoticeView(notice: .openAppFirst) }
                tile(.small) { WidgetNoticeView(notice: .sharingUnavailable) }
            }
        }
        .padding(20)
        .background(Color(.systemGroupedBackground))
    }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 14) {
                content()
            }
        }
    }

    private func tile(_ slot: Slot, @ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(slot.margin)
            .frame(width: slot.size.width, height: slot.size.height)
            .background(slot.margin > 0 ? Color(.systemBackground) : Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: slot.margin > 0 ? 22 : 12, style: .continuous))
            // A red outline marks the exact widget bounds, so clipped content is easy to spot.
            .overlay(RoundedRectangle(cornerRadius: slot.margin > 0 ? 22 : 12, style: .continuous).stroke(Color.red.opacity(0.35), lineWidth: 0.5))
    }

    private static func outputFolder() -> URL {
        if let path = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("widget-snapshots", isDirectory: true)
    }
}

// MARK: - Sample data

private struct SampleData {
    let now = Date(timeIntervalSince1970: 1_767_000_000)
    let zone: ZoneWidgetSnapshot
    let worker: WorkerWidgetSnapshot
    let pages: PagesWidgetSnapshot
    let status: CFStatusWidgetSnapshot
    let attention: AttentionWidgetSnapshot
    let attentionClear: AttentionWidgetSnapshot

    init(_ sample: WidgetSnapshotSheets.Sample) {
        let updated = now.addingTimeInterval(-300)
        switch sample {
        case .typical:
            zone = ZoneWidgetSnapshot(id: "z1", name: "example.com", status: "active", plan: "Free", requests24h: 124_500,
                                      bytes24h: 2_450_000_000, cachedRatio: 0.78, threats24h: 142, isProxied: true,
                                      lastUpdated: updated)
            worker = WorkerWidgetSnapshot(id: "w1", name: "api-gateway", requests24h: 48_200, errors24h: 12, cpuTimeMs: 3.4,
                                          successRate: 0.9975, lastUpdated: updated)
            pages = PagesWidgetSnapshot(id: "p1", name: "moemail", subdomain: "moemail-6f8.pages.dev", productionBranch: "main",
                                        latestStatus: "success", requests24h: 9_800, errors24h: 0, lastUpdated: updated)
            status = CFStatusWidgetSnapshot(indicator: "none", description: "All Systems Operational", activeIncidentsCount: 0,
                                            latestIncidentTitle: nil, lastUpdated: updated)
        case .stress:
            zone = ZoneWidgetSnapshot(id: "z2", name: "very-long-subdomain-name.example-company-domain.com", status: "pending",
                                      plan: "Enterprise", requests24h: 987_654_321, bytes24h: 9_876_543_210_987,
                                      cachedRatio: 1, threats24h: 1_234_567, isProxied: true,
                                      lastUpdated: now.addingTimeInterval(-7_200))
            worker = WorkerWidgetSnapshot(id: "w2", name: "production-image-resizer-worker-with-a-long-name",
                                          requests24h: 123_456_789, errors24h: 98_765, cpuTimeMs: 12_345.6,
                                          successRate: 0.9123, lastUpdated: updated)
            pages = PagesWidgetSnapshot(id: "p2", name: "marketing-site-for-the-big-launch-2027",
                                        subdomain: "marketing-site-for-the-big-launch-2027.pages.dev",
                                        productionBranch: "release/2027-q1-launch-candidate", latestStatus: "failure",
                                        requests24h: 45_678_901, errors24h: 23_456, lastUpdated: updated)
            status = CFStatusWidgetSnapshot(indicator: "major",
                                            description: "Partial System Outage Affecting Multiple Regions",
                                            activeIncidentsCount: 12,
                                            latestIncidentTitle: "Increased latency and errors for Workers and Pages deployments in Asia Pacific",
                                            lastUpdated: updated)
        }
        attentionClear = AttentionWidgetSnapshot(items: [], totalCount: 0, lastUpdated: now.addingTimeInterval(-300))
        attention = sample == .typical ? .preview(now: now.addingTimeInterval(-300)) : Self.longAttention(now: now)
    }

    /// Eight items with long names (the snapshot keeps at most eight) out of twelve.
    private static func longAttention(now: Date) -> AttentionWidgetSnapshot {
        let kinds: [AttentionKind] = [.cloudflareIncident, .certificateProblem, .failedDeployment, .certificateExpiring,
                                      .pendingZone, .pausedZone, .developmentMode, .pendingZone]
        let items = kinds.enumerated().map { index, kind in
            AttentionWidgetSnapshot.Item(kind: kind.rawValue, targetId: "z\(index)", title: "very-long-subdomain-\(index).example-company-domain.com")
        }
        return AttentionWidgetSnapshot(items: items, totalCount: 12, lastUpdated: now.addingTimeInterval(-7_200))
    }
}
