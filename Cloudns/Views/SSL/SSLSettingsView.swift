import SwiftUI

// MARK: - SSLSettingsView

/// SSL/TLS feature page: encryption mode, edge certificate switches, protocol settings and HSTS.
struct SSLSettingsView: View {
    let zoneId: String
    @StateObject private var viewModel = SSLSettingsViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    var body: some View {
        List {
            FeatureHintSection(
                summary: "Manage end-to-end encryption, edge certificates, and security protocols.",
                detail: """
                Encryption mode decides how Cloudflare talks to your origin. Edge certificate and protocol \
                settings apply between visitors and Cloudflare.
                """,
                learnMoreURL: CloudflareDocs.ssl
            )

            Section {
                FeaturePickerRow(
                    title: "Encryption Mode",
                    icon: AppSymbol.lock,
                    settingId: "ssl",
                    zoneId: zoneId,
                    selection: viewModel.sslMode,
                    options: [
                        FeatureOption(value: "off", title: "Off (not secure)"),
                        FeatureOption(value: "flexible", title: "Flexible"),
                        FeatureOption(value: "full", title: "Full"),
                        FeatureOption(value: "strict", title: "Full (Strict)")
                    ],
                    isReady: isReady
                ) { mode in
                    viewModel.runWrite(successToast: "SSL Mode Updated") { await viewModel.updateSSLMode(zoneId: zoneId, mode: mode) }
                }
            } header: {
                Text("SSL/TLS Encryption Mode")
            } footer: {
                FeatureFooter(text: "Full or Full (Strict) is recommended if your origin server has an active SSL certificate.")
            }

            Section {
                FeatureToggleRow(
                    title: "Always Use HTTPS", icon: AppSymbol.redirect,
                    settingId: "always_use_https", zoneId: zoneId,
                    isOn: viewModel.alwaysUseHTTPS, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: "Always Use HTTPS Updated") { await viewModel.updateAlwaysUseHTTPS(zoneId: zoneId, isOn: isOn) }
                }
                FeatureToggleRow(
                    title: "Automatic HTTPS Rewrites", icon: AppSymbol.transform,
                    settingId: "automatic_https_rewrites", zoneId: zoneId,
                    isOn: viewModel.automaticHTTPSRewrites, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: """
                    Automatic HTTPS Rewrites Updated
                    """) { await viewModel.updateAutomaticHTTPSRewrites(zoneId: zoneId, isOn: isOn) }
                }
            } header: {
                Text("Edge Certificates")
            } footer: {
                FeatureFooter(text: "Redirect all incoming HTTP requests to HTTPS and prevent mixed content warnings.")
            }

            Section {
                FeaturePickerRow(
                    title: "Minimum TLS Version",
                    icon: AppSymbol.lockShield,
                    settingId: "min_tls_version",
                    zoneId: zoneId,
                    selection: viewModel.minTLSVersion,
                    options: ["1.0", "1.1", "1.2", "1.3"].map { FeatureOption(value: $0, title: "TLS \($0)") },
                    isReady: isReady
                ) { version in
                    viewModel.runWrite(successToast: "Minimum TLS Version Updated") { await viewModel.updateMinTLSVersion(zoneId: zoneId, version: version) }
                }
                FeatureToggleRow(
                    title: "TLS 1.3", icon: AppSymbol.boltShield,
                    settingId: "tls_1_3", zoneId: zoneId,
                    isOn: viewModel.tls13.isEnabled, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: "TLS 1.3 Updated") { await viewModel.updateTLS13(zoneId: zoneId, isOn: isOn) }
                }
                FeatureToggleRow(
                    title: "Opportunistic Encryption", icon: AppSymbol.key,
                    settingId: "opportunistic_encryption", zoneId: zoneId,
                    isOn: viewModel.opportunisticEncryption, isReady: isReady
                ) { isOn in
                    viewModel.runWrite(successToast: """
                    Opportunistic Encryption Updated
                    """) { await viewModel.updateOpportunisticEncryption(zoneId: zoneId, isOn: isOn) }
                }
            } header: {
                Text("Advanced SSL/TLS Settings")
            } footer: {
                FeatureFooter(text: viewModel.tls13 == .zeroRTT
                    ? "TLS 1.3 is on with 0-RTT resumption."
                    : "Configure minimum TLS cipher versions and privacy routing features.")
            }

            hstsSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("SSL/TLS")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading SSL/TLS Settings…"
        )
        .refreshable {
            await viewModel.fetchSettings(zoneId: zoneId)
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        ), actions: {
            Button("OK", role: .cancel) {}
        }, message: {
            Text(verbatim: CloudflareErrorPresenter.present(viewModel.errorMessage ?? "").summary)
        })
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }

    /// Preset max-age values plus the current one when it is not a preset.
    private var hstsMaxAgeOptions: [FeatureOption<Int>] {
        var options = [
            FeatureOption(value: 2_592_000, title: "1 Month"),
            FeatureOption(value: 7_776_000, title: "3 Months"),
            FeatureOption(value: 15_552_000, title: "6 Months"),
            FeatureOption(value: 31_536_000, title: "12 Months")
        ]
        if !options.contains(where: { $0.value == viewModel.hstsMaxAge }) {
            options.append(FeatureOption(
                value: viewModel.hstsMaxAge,
                title: LocalizedStringKey("\(viewModel.hstsMaxAge)s")
            ))
            options.sort { $0.value < $1.value }
        }
        return options
    }

    // MARK: - HSTS

    /// HSTS is edited as a draft and written with one save, because its fields go out together.
    private var hstsSection: some View {
        Section {
            FeatureToggleRow(
                title: "Enable HSTS", icon: AppSymbol.certificate,
                settingId: "security_header", zoneId: zoneId,
                isOn: viewModel.hstsEnabled, isReady: isReady
            ) { enabled in
                viewModel.hstsEnabled = enabled
            }
            if viewModel.hstsEnabled {
                // Draft rows: `settingId: nil` because nothing is written until Save below.
                FeaturePickerRow(
                    title: "Max-Age", icon: AppSymbol.clock,
                    settingId: nil, selection: viewModel.hstsMaxAge,
                    options: hstsMaxAgeOptions,
                    isReady: isReady
                ) { viewModel.hstsMaxAge = $0 }
                FeatureToggleRow(
                    title: "Include Subdomains", icon: AppSymbol.domain,
                    settingId: nil, isOn: viewModel.hstsIncludeSubdomains, isReady: isReady
                ) { viewModel.hstsIncludeSubdomains = $0 }
                FeatureToggleRow(
                    title: "No-Sniff Header", icon: AppSymbol.conceal,
                    settingId: nil, isOn: viewModel.hstsNoSniff, isReady: isReady
                ) { viewModel.hstsNoSniff = $0 }
                FeatureToggleRow(
                    title: "Preload Approval", icon: AppSymbol.network,
                    settingId: nil, isOn: viewModel.hstsPreload, isReady: isReady
                ) { viewModel.hstsPreload = $0 }
            }
            // Outside the enabled block: turning HSTS off must be saveable too.
            Button {
                HapticManager.impact(.medium)
                viewModel.runWrite(successToast: "HSTS Settings Saved") {
                    await viewModel.updateHSTS(
                        zoneId: zoneId,
                        enabled: viewModel.hstsEnabled,
                        maxAge: viewModel.hstsMaxAge,
                        subdomains: viewModel.hstsIncludeSubdomains,
                        nosniff: viewModel.hstsNoSniff,
                        preload: viewModel.hstsPreload
                    )
                }
            } label: {
                Text("Save HSTS Settings")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .accentProminentButton()
        } header: {
            Text("HSTS (Strict Transport Security)")
        } footer: {
            FeatureFooter(text: "Enforcing HSTS tells browsers to never load your site over plain HTTP.")
        }
        .disabled(!viewModel.hasFetchedData)
    }
}
