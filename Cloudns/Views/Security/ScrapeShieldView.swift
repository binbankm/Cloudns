import SwiftUI

// MARK: - ScrapeShieldView

/// Scrape Shield feature page: Email Address Obfuscation and Hotlink Protection.
struct ScrapeShieldView: View {
    let zoneId: String

    @StateObject private var viewModel = ScrapeShieldViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchSettings(zoneId: zoneId) }) {
            FeatureHintSection(
                summary: "Protect your content from scrapers, hotlinkers, and email harvesters.",
                detail: """
                Email obfuscation hides addresses from bots while visitors still see them; hotlink \
                protection stops other sites from embedding your images.
                """,
                learnMoreURL: CloudflareDocs.scrapeShield
            )

            PlanAwareErrorSection(message: viewModel.hasFetchedData ? viewModel.errorMessage : nil)

            UnifiedCardSection(title: "Content Protections") {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Email Obfuscation", icon: AppSymbol.emailShield,
                        settingId: "email_obfuscation", zoneId: zoneId,
                        isOn: viewModel.emailObfuscationEnabled, isReady: isReady,
                        badge: PlanBadge(feature: .emailObfuscation, zoneId: zoneId)
                    ) { isOn in
                        viewModel.runWrite(successToast: "Email Obfuscation Updated") {
                            await viewModel.updateEmailObfuscation(zoneId: zoneId, isOn: isOn)
                        }
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Hotlink Protection", icon: AppSymbol.image,
                        settingId: "hotlink_protection", zoneId: zoneId,
                        isOn: viewModel.hotlinkProtectionEnabled, isReady: isReady,
                        badge: PlanBadge(feature: .hotlinkProtection, zoneId: zoneId)
                    ) { isOn in
                        viewModel.runWrite(successToast: "Hotlink Protection Updated") {
                            await viewModel.updateHotlinkProtection(zoneId: zoneId, isOn: isOn)
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Scrape Shield Settings…",
            error: !viewModel.hasFetchedData && !viewModel.isLoading ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchSettings(zoneId: zoneId) } }
        )
        .navigationTitle("Scrape Shield")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }
}
