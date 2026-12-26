import SwiftUI

// MARK: - ScrapeShieldView

/// Scrape Shield feature page: Email Address Obfuscation and Hotlink Protection.
struct ScrapeShieldView: View {
    let zoneId: String

    @StateObject private var viewModel = ScrapeShieldViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    var body: some View {
        List {
            FeatureHintSection(
                summary: "Protect your content from scrapers, hotlinkers, and email harvesters.",
                detail: """
                Email obfuscation hides addresses from bots while visitors still see them; hotlink \
                protection stops other sites from embedding your images.
                """,
                learnMoreURL: CloudflareDocs.scrapeShield
            )

            PlanAwareErrorSection(message: viewModel.errorMessage)

            Section {
                FeatureToggleRow(
                    title: "Email Obfuscation", icon: AppSymbol.emailShield,
                    settingId: "email_obfuscation", zoneId: zoneId,
                    isOn: viewModel.emailObfuscationEnabled, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: "Email Obfuscation Updated") {
                        await viewModel.updateEmailObfuscation(zoneId: zoneId, isOn: isOn)
                    }
                }
                FeatureToggleRow(
                    title: "Hotlink Protection", icon: AppSymbol.image,
                    settingId: "hotlink_protection", zoneId: zoneId,
                    isOn: viewModel.hotlinkProtectionEnabled, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: "Hotlink Protection Updated") {
                        await viewModel.updateHotlinkProtection(zoneId: zoneId, isOn: isOn)
                    }
                }
            } header: {
                Text("Content Protections")
            } footer: {
                FeatureFooter(text: """
                These protections safeguard your site without impacting legitimate visitors. Email \
                obfuscation prevents scraping, while hotlink protection blocks external image stealing.
                """)
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Scrape Shield Settings…"
        )
        .refreshable {
            await viewModel.fetchSettings(zoneId: zoneId)
        }
        .navigationTitle("Scrape Shield")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }
}
