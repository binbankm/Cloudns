import SwiftUI

// MARK: - NetworkCenterView

/// Network feature page: IPv6, WebSockets, HTTP/2, HTTP/3, IP Geolocation and the origin's
/// maximum HTTP version.
struct NetworkCenterView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel = NetworkSettingsViewModel()

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }

    private let originVersionOptions: [FeatureOption<String>] = [
        FeatureOption(value: "2", title: "HTTP/2"),
        FeatureOption(value: "1", title: "HTTP/1.1")
    ]

    var body: some View {
        List {
            FeatureHintSection(
                summary: "Manage network protocols and connectivity for \(zoneName).",
                detail: "Protocol switches apply between visitors and Cloudflare; Origin Max Protocol applies between Cloudflare and your server.",
                learnMoreURL: CloudflareDocs.network
            )

            PlanAwareErrorSection(message: viewModel.errorMessage)

            Section {
                FeatureToggleRow(
                    title: "IPv6 Compatibility", icon: AppSymbol.network,
                    settingId: "ipv6", zoneId: zoneId,
                    isOn: viewModel.ipv6, isReady: isReady,
                    viewModel: viewModel, onToast: "IPv6 Enabled", offToast: "IPv6 Disabled"
                ) {
                    await viewModel.updateIPv6(zoneId: zoneId, isOn: $0)
                }
                FeatureToggleRow(
                    title: "WebSockets", icon: AppSymbol.upDownSquare,
                    settingId: "websockets", zoneId: zoneId,
                    isOn: viewModel.websockets, isReady: isReady,
                    viewModel: viewModel, onToast: "WebSockets Enabled", offToast: "WebSockets Disabled"
                ) {
                    await viewModel.updateWebsockets(zoneId: zoneId, isOn: $0)
                }
            } header: {
                Text("Core Protocols")
            } footer: {
                FeatureFooter(text: "Modern network protocols accelerate delivery and provide better connection resilience.")
            }

            Section {
                FeatureToggleRow(
                    title: "HTTP/2", icon: AppSymbol.hyperdrive,
                    settingId: "http2", zoneId: zoneId,
                    isOn: viewModel.http2, isReady: isReady,
                    viewModel: viewModel, onToast: "HTTP/2 Enabled", offToast: "HTTP/2 Disabled"
                ) {
                    await viewModel.updateHTTP2(zoneId: zoneId, isOn: $0)
                }
                FeatureToggleRow(
                    title: "HTTP/3 (QUIC)", icon: AppSymbol.speed,
                    settingId: "http3", zoneId: zoneId,
                    isOn: viewModel.http3, isReady: isReady,
                    viewModel: viewModel, onToast: "HTTP/3 QUIC Enabled", offToast: "HTTP/3 QUIC Disabled"
                ) {
                    await viewModel.updateHTTP3(zoneId: zoneId, isOn: $0)
                }
            } header: {
                Text("HTTP & Transport Acceleration")
            } footer: {
                FeatureFooter(text: "HTTP/2 and HTTP/3 (QUIC) drastically reduce page load latency and handshake round trips.")
            }

            Section {
                FeatureToggleRow(
                    title: "IP Geolocation", icon: AppSymbol.location,
                    settingId: "ip_geolocation", zoneId: zoneId,
                    isOn: viewModel.ipGeolocation, isReady: isReady,
                    viewModel: viewModel, onToast: "IP Geolocation Enabled", offToast: "IP Geolocation Disabled"
                ) {
                    await viewModel.updateIPGeolocation(zoneId: zoneId, isOn: $0)
                }
                FeaturePickerRow(
                    title: "Origin Max Protocol", icon: AppSymbol.dnsRecords,
                    settingId: "origin_max_http_version", zoneId: zoneId,
                    selection: viewModel.originMaxHttpVersion, options: originVersionOptions, isReady: isReady
                ) { version in
                    viewModel.runWrite(successToast: "Origin Protocol Updated") {
                        await viewModel.updateOriginMaxHTTPVersion(zoneId: zoneId, version: version)
                    }
                }
            } header: {
                Text("Advanced Routing")
            } footer: {
                FeatureFooter(text: "IP Geolocation includes visitor country code in the CF-IPCountry header.")
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Network Settings…"
        )
        .refreshable {
            await viewModel.fetchSettings(zoneId: zoneId)
        }
        .navigationTitle("Network")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
    }
}
