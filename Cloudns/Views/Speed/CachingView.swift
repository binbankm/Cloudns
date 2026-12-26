import SwiftUI

// MARK: - CachingView

/// Caching feature page: cache level, browser TTL, Always Online, Development Mode, custom purge
/// and Purge Everything.
struct CachingView: View {
    let zoneId: String
    let zoneName: String

    init(zoneId: String, zoneName: String = "") {
        self.zoneId = zoneId
        self.zoneName = zoneName
    }

    @StateObject private var viewModel = CachingViewModel()
    @State private var showingPurgeAlert = false
    @State private var purgeTarget: CachePurgeTarget = .url
    @State private var purgeInputText = ""

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    private let cacheLevelOptions: [FeatureOption<String>] = [
        FeatureOption(value: "basic", title: "Basic"),
        FeatureOption(value: "simplified", title: "Simplified"),
        FeatureOption(value: "aggressive", title: "Standard")
    ]

    private let browserTTLOptions: [FeatureOption<Int>] = [
        FeatureOption(value: 0, title: "Respect Existing Headers"),
        FeatureOption(value: 1800, title: "30 Minutes"),
        FeatureOption(value: 3600, title: "1 Hour"),
        FeatureOption(value: 14400, title: "4 Hours"),
        FeatureOption(value: 28800, title: "8 Hours"),
        FeatureOption(value: 86400, title: "1 Day"),
        FeatureOption(value: 691_200, title: "8 Days"),
        FeatureOption(value: 2_592_000, title: "1 Month"),
        FeatureOption(value: 31_536_000, title: "1 Year")
    ]

    var body: some View {
        List {
            FeatureHintSection(
                summary: "Manage edge cache levels, TTL expiration, and purge cache assets.",
                detail: """
                Cache level decides how query strings are cached; browser cache TTL decides how long \
                visitors keep files. Purge removes copies from Cloudflare's edge so the next request \
                fetches your origin.
                """,
                learnMoreURL: CloudflareDocs.cache
            )

            PlanAwareErrorSection(message: viewModel.errorMessage)

            Section {
                FeaturePickerRow(
                    title: "Cache Level", icon: AppSymbol.cacheLevel,
                    settingId: "cache_level", zoneId: zoneId,
                    selection: viewModel.cacheLevel, options: cacheLevelOptions, isReady: isReady
                ) { level in
                    viewModel.runWrite(successToast: "Cache Level Updated") { await viewModel.updateCacheLevel(zoneId: zoneId, level: level) }
                }
                FeaturePickerRow(
                    title: "Browser Cache TTL", icon: AppSymbol.clock,
                    settingId: "browser_cache_ttl", zoneId: zoneId,
                    selection: viewModel.browserCacheTTL, options: browserTTLOptions, isReady: isReady
                ) { ttl in
                    viewModel.runWrite(successToast: "Browser TTL Updated") { await viewModel.updateBrowserCacheTTL(zoneId: zoneId, ttl: ttl) }
                }
                FeatureToggleRow(
                    title: "Always Online", icon: AppSymbol.cloud,
                    settingId: "always_online", zoneId: zoneId,
                    isOn: viewModel.alwaysOnline, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: isOn ? "Always Online Enabled" : "Always Online Disabled") {
                        await viewModel.updateAlwaysOnline(zoneId: zoneId, isOn: isOn)
                    }
                }
                FeatureToggleRow(
                    title: "Development Mode", icon: AppSymbol.developmentMode,
                    settingId: "development_mode", zoneId: zoneId,
                    isOn: viewModel.developmentMode, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: isOn ? "Dev Mode Enabled (Bypassing Cache)" : "Dev Mode Disabled") {
                        await viewModel.updateDevelopmentMode(zoneId: zoneId, isOn: isOn)
                    }
                }
            } header: {
                Text("Caching Configuration")
            } footer: {
                FeatureFooter(text: "Development Mode bypasses the cache so changes show immediately, and turns itself off after 3 hours.")
            }

            purgeSection

            Section {
                FeatureDestructiveRow(title: "Purge Everything", icon: AppSymbol.purge, isRunning: viewModel.isPurging) {
                    showingPurgeAlert = true
                }
                .disabled(!viewModel.hasFetchedData)
            } header: {
                Text("Purge Cache")
            } footer: {
                FeatureFooter(text: "Purging everything removes all cached resources from Cloudflare's global edge network immediately.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .navigationTitle("Caching")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Caching Settings…"
        )
        .refreshable {
            await viewModel.fetchSettings(zoneId: zoneId)
        }
        .confirmationDialog(
            "Purge Everything?",
            isPresented: $showingPurgeAlert,
            titleVisibility: .visible
        ) {
            Button("Purge Everything", role: .destructive) {
                Task {
                    // The view model shows the success or failure toast itself.
                    await viewModel.purgeCacheEverything(zoneId: zoneId)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Purging all cached resources can temporarily degrade origin server performance while assets re-cache.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }

    // MARK: - Custom purge

    private var purgeSection: some View {
        Section {
            Picker("Purge By", selection: $purgeTarget) {
                ForEach(CachePurgeTarget.allCases) { target in
                    Text(title(for: target)).tag(target)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!viewModel.hasFetchedData)

            LabeledFormField(
                title: title(for: purgeTarget), text: $purgeInputText,
                prompt: placeholder(for: purgeTarget), keyboard: .URL, isTechnical: true
            )
            .submitLabel(.done)
            .disabled(!viewModel.hasFetchedData || viewModel.isPurging)
            .onSubmit(submitPurge)

            ToolRunButton(
                title: buttonTitle(for: purgeTarget),
                systemImage: AppSymbol.purge,
                isRunning: viewModel.isPurging,
                isDisabled: purgeTarget.values(from: purgeInputText).isEmpty || !viewModel.hasFetchedData,
                action: submitPurge
            )
        } header: {
            Text("Custom Cache Purge")
        } footer: {
            FeatureFooter(text: footnote(for: purgeTarget))
        }
    }

    private func submitPurge() {
        guard !viewModel.isPurging else { return }
        Task {
            // The view model shows the success or failure toast; keep the input when it failed.
            if await viewModel.purge(purgeTarget, input: purgeInputText, zoneId: zoneId) {
                purgeInputText = ""
            }
        }
    }

    private func title(for target: CachePurgeTarget) -> LocalizedStringKey {
        switch target {
        case .url: return "URL"
        case .host: return "Host"
        case .prefix: return "Prefix"
        case .tag: return "Tag"
        }
    }

    /// Example input built from the zone's own name, so the placeholder matches what to type.
    private func placeholder(for target: CachePurgeTarget) -> String {
        let host = zoneName.isEmpty ? "example.com" : zoneName
        switch target {
        case .url: return "https://\(host)/style.css"
        case .host: return "assets.\(host)"
        case .prefix: return "https://\(host)/images/"
        case .tag: return "static-v1"
        }
    }

    private func buttonTitle(for target: CachePurgeTarget) -> LocalizedStringKey {
        switch target {
        case .url: return "Purge by URL"
        case .host: return "Purge by Host"
        case .prefix: return "Purge by Prefix"
        case .tag: return "Purge by Tag"
        }
    }

    private func footnote(for target: CachePurgeTarget) -> LocalizedStringKey {
        switch target {
        case .url: return "Purge one or more exact URLs. Available on all plans."
        case .host: return "Purge all cached resources for a hostname. Available on all plans; purge rate limits depend on your plan."
        case .prefix: return "Purge all files under a path prefix. Available on all plans; purge rate limits depend on your plan."
        case .tag: return "Purge all cached assets with a given Cache-Tag header. Available on all plans; purge rate limits depend on your plan."
        }
    }
}
