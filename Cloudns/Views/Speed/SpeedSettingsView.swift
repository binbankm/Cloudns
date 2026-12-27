import SwiftUI

// MARK: - SpeedSettingsView

/// Speed feature page: Speed Brain, Cloudflare Fonts, Smart Tiered Cache, Early Hints,
/// Rocket Loader and Polish.
struct SpeedSettingsView: View {
    let zoneId: String

    @StateObject private var viewModel = SpeedSettingsViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    private var polishOptions: [FeatureOption<String>] {
        var options = [
            FeatureOption(value: "off", title: "Off"),
            FeatureOption(value: "lossless", title: "Lossless"),
            FeatureOption(value: "lossy", title: "Lossy")
        ]
        if !options.contains(where: { $0.value == viewModel.polish }) {
            options.append(FeatureOption(value: viewModel.polish, title: LocalizedStringKey(viewModel.polish)))
        }
        return options
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchSettings(zoneId: zoneId) }) {
            FeatureHintSection(
                summary: "Supercharge site performance, CDN caching, and edge asset delivery.",
                detail: "These switches change how Cloudflare delivers pages, scripts, fonts and images. Each one can be turned back off at any time.",
                learnMoreURL: CloudflareDocs.speed
            )

            if let errorMessage = viewModel.hasFetchedData ? viewModel.errorMessage : nil, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            UnifiedCardSection(title: "Smart Acceleration") {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Speed Brain", icon: AppSymbol.ai,
                        settingId: "speed_brain", zoneId: zoneId,
                        isOn: viewModel.speedBrain, isReady: isReady,
                        viewModel: viewModel, onToast: "Speed Brain Enabled", offToast: "Speed Brain Disabled"
                    ) {
                        await viewModel.updateSpeedBrain(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Cloudflare Fonts", icon: AppSymbol.textFormat,
                        settingId: "fonts", zoneId: zoneId,
                        isOn: viewModel.fonts, isReady: isReady,
                        viewModel: viewModel, onToast: "Fonts Acceleration Enabled", offToast: "Fonts Acceleration Disabled"
                    ) {
                        await viewModel.updateFonts(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Smart Tiered Cache", icon: AppSymbol.tieredCache,
                        settingId: SpeedSettingsService.smartTieredCacheId, zoneId: zoneId,
                        isOn: viewModel.tieredCache, isReady: isReady,
                        badge: PlanBadge(feature: .tieredCacheSmartTopology, zoneId: zoneId),
                        viewModel: viewModel, onToast: "Smart Tiered Cache Enabled", offToast: "Smart Tiered Cache Disabled"
                    ) {
                        await viewModel.updateTieredCache(zoneId: zoneId, isOn: $0)
                    }
                }
            }

            UnifiedCardSection(title: Text("Compression & Script Loading"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Early Hints (HTTP 103)", icon: AppSymbol.earlyHints,
                        settingId: "early_hints", zoneId: zoneId,
                        isOn: viewModel.earlyHints, isReady: isReady,
                        viewModel: viewModel, onToast: "Early Hints Enabled", offToast: "Early Hints Disabled"
                    ) {
                        await viewModel.updateEarlyHints(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Rocket Loader™", icon: AppSymbol.flame,
                        settingId: "rocket_loader", zoneId: zoneId,
                        isOn: viewModel.rocketLoader, isReady: isReady,
                        viewModel: viewModel, onToast: "Rocket Loader™ Enabled", offToast: "Rocket Loader™ Disabled"
                    ) {
                        await viewModel.updateRocketLoader(zoneId: zoneId, isOn: $0)
                    }
                }
            }, footer: {
                FeatureFooter(text: """
                Cloudflare now applies Brotli compression automatically, so it is no longer a setting. \
                Rocket Loader defers JavaScript execution.
                """)
            })

            UnifiedCardSection(title: "Image Optimization") {
                UnifiedCardGroup {
                    FeaturePickerRow(
                        title: "Polish (WebP)", icon: AppSymbol.image,
                        settingId: "polish", zoneId: zoneId,
                        selection: viewModel.polish, options: polishOptions, isReady: isReady,
                        badge: PlanBadge(feature: .polish, zoneId: zoneId)
                    ) { value in
                        viewModel.runWrite(successToast: "Polish Updated") { await viewModel.updatePolish(zoneId: zoneId, value: value) }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Speed Settings…",
            error: !viewModel.hasFetchedData && !viewModel.isLoading ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchSettings(zoneId: zoneId) } }
        )
        .navigationTitle("Speed Optimization")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }
}
