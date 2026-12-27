import SwiftUI

// MARK: - NetworkCenterView

/// Network feature page: IPv6, WebSockets, HTTP/2, HTTP/3, IP Geolocation and the origin's
/// maximum HTTP version.
struct NetworkCenterView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel = NetworkSettingsViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    private var h2PrioritizationOptions: [FeatureOption<String>] {
        var options = [
            FeatureOption(value: "off", title: "Off"),
            FeatureOption(value: "on", title: "On"),
            FeatureOption(value: "custom", title: "Custom")
        ]
        if !options.contains(where: { $0.value == viewModel.h2Prioritization }) {
            options.append(FeatureOption(
                value: viewModel.h2Prioritization,
                verbatim: APIValueLabel.string(viewModel.h2Prioritization)
            ))
        }
        return options
    }

    private var originVersionOptions: [FeatureOption<String>] {
        var options = [
            FeatureOption(value: "2", title: "HTTP/2"),
            FeatureOption(value: "1", title: "HTTP/1.1")
        ]
        if !options.contains(where: { $0.value == viewModel.originMaxHttpVersion }) {
            options.append(FeatureOption(
                value: viewModel.originMaxHttpVersion,
                verbatim: APIValueLabel.string(viewModel.originMaxHttpVersion)
            ))
        }
        return options
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchSettings(zoneId: zoneId) }) {
            FeatureHintSection(
                summary: "Protocol switches apply between visitors and Cloudflare; Origin Max Protocol applies between Cloudflare and your server.",
                learnMoreURL: CloudflareDocs.network
            )

            if let errorMessage = viewModel.hasFetchedData ? viewModel.errorMessage : nil, !errorMessage.isEmpty {
                PlanAwareErrorSection(message: errorMessage)
            }

            UnifiedCardSection(title: "Core Protocols") {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "IPv6 Compatibility", icon: AppSymbol.network,
                        settingId: "ipv6", zoneId: zoneId,
                        isOn: viewModel.ipv6, isReady: isReady,
                        viewModel: viewModel, onToast: "IPv6 Enabled", offToast: "IPv6 Disabled"
                    ) {
                        await viewModel.updateIPv6(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "WebSockets", icon: AppSymbol.upDownSquare,
                        settingId: "websockets", zoneId: zoneId,
                        isOn: viewModel.websockets, isReady: isReady,
                        viewModel: viewModel, onToast: "WebSockets Enabled", offToast: "WebSockets Disabled"
                    ) {
                        await viewModel.updateWebsockets(zoneId: zoneId, isOn: $0)
                    }
                }
            }

            UnifiedCardSection(title: "HTTP & Transport Acceleration") {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "HTTP/2", icon: AppSymbol.hyperdrive,
                        settingId: "http2", zoneId: zoneId,
                        isOn: viewModel.http2, isReady: isReady,
                        subtitle: Text("On for every plan; turning it off needs Pro"),
                        badge: PlanBadge(feature: .http2Customization, zoneId: zoneId),
                        viewModel: viewModel, onToast: "HTTP/2 Enabled", offToast: "HTTP/2 Disabled"
                    ) {
                        await viewModel.updateHTTP2(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeaturePickerRow(
                        title: "HTTP/2 Prioritization", icon: AppSymbol.speed,
                        settingId: "h2_prioritization", zoneId: zoneId,
                        selection: viewModel.h2Prioritization, options: h2PrioritizationOptions, isReady: isReady,
                        badge: PlanBadge(feature: .enhancedHTTP2Prioritization, zoneId: zoneId)
                    ) { value in
                        viewModel.runWrite(successToast: "Saved") {
                            await viewModel.updateH2Prioritization(zoneId: zoneId, value: value)
                        }
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "HTTP/3 (QUIC)", icon: AppSymbol.speed,
                        settingId: "http3", zoneId: zoneId,
                        isOn: viewModel.http3, isReady: isReady,
                        viewModel: viewModel, onToast: "HTTP/3 QUIC Enabled", offToast: "HTTP/3 QUIC Disabled"
                    ) {
                        await viewModel.updateHTTP3(zoneId: zoneId, isOn: $0)
                    }
                }
            }

            UnifiedCardSection(title: Text("Advanced Routing"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "IP Geolocation", icon: AppSymbol.location,
                        settingId: "ip_geolocation", zoneId: zoneId,
                        isOn: viewModel.ipGeolocation, isReady: isReady,
                        viewModel: viewModel, onToast: "IP Geolocation Enabled", offToast: "IP Geolocation Disabled"
                    ) {
                        await viewModel.updateIPGeolocation(zoneId: zoneId, isOn: $0)
                    }
                    UnifiedCardDivider()
                    FeaturePickerRow(
                        title: "Origin Max Protocol", icon: AppSymbol.dnsRecords,
                        settingId: "origin_max_http_version", zoneId: zoneId,
                        selection: viewModel.originMaxHttpVersion, options: originVersionOptions, isReady: isReady
                    ) { version in
                        viewModel.runWrite(successToast: "Origin Protocol Updated") {
                            await viewModel.updateOriginMaxHTTPVersion(zoneId: zoneId, version: version)
                        }
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Origin Error Page Pass-thru", icon: AppSymbol.warning,
                        settingId: "origin_error_page_pass_thru", zoneId: zoneId,
                        isOn: viewModel.originErrorPagePassThru, isReady: isReady,
                        badge: PlanBadge(feature: .originErrorPagePassThru, zoneId: zoneId),
                        viewModel: viewModel, onToast: "Saved", offToast: "Saved"
                    ) {
                        await viewModel.updateOriginErrorPagePassThru(zoneId: zoneId, isOn: $0)
                    }
                }
            }, footer: {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                    FeatureFooter(text: "IP Geolocation includes visitor country code in the CF-IPCountry header.")
                    FeatureFooter(
                        text: "Origin Error Page Pass-thru serves your origin's 502 and 504 error pages instead of Cloudflare's."
                    )
                }
            })
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Network Settings…",
            error: !viewModel.hasFetchedData && !viewModel.isLoading ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchSettings(zoneId: zoneId) } }
        )
        .navigationTitle("Network")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }
}
