import SwiftUI

// MARK: - IPLookupToolView

/// IP lookup: location, ASN / organization and whether the address is Cloudflare's edge.
struct IPLookupToolView: View {
    @StateObject private var viewModel = IPLookupViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .ipLookup,
                detail: "Looks up an IP address's ASN, organization, and approximate geolocation."
            )
            Section {
                ToolQueryField(
                    prompt: "e.g. 1.1.1.1 or 104.21.45.12",
                    text: $viewModel.ipInput,
                    systemImage: AppSymbol.locationCircle,
                    // IPv6 needs hex letters, which the numbers-and-punctuation pad lacks.
                    keyboard: .asciiCapable,
                    focus: $isFieldFocused,
                    onSubmit: performQuery
                )
                ToolRunButton(
                    title: "Lookup IP Geolocation & ASN",
                    runningTitle: "Querying BGP & Geo…",
                    systemImage: AppSymbol.location,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.ipInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: performQuery
                )
            } header: {
                Text("Target IP Address")
            }

            if viewModel.isLoading && viewModel.lookupResult == nil {
                Section {
                    ToolLoadingRow(message: "Querying IP…")
                }
            } else if let result = viewModel.lookupResult {
                Section("IP Identification") {
                    identificationRows(result: result)
                }
                if result.asn != nil || result.org != nil {
                    Section("Autonomous System (ASN)") {
                        asnRows(result: result)
                    }
                }
                if hasGeoRows(result) {
                    Section("Geographical Location") {
                        geoRows(result: result)
                    }
                }
                if result.asn == nil && result.org == nil && !hasGeoRows(result) {
                    ToolEmptyHint(text: "The lookup provider returned no network or location details for this address.")
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else {
                ToolEmptyHint(text: "Enter an IPv4 or IPv6 address to see where it is and which network owns it.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        // A result belongs to the address it was looked up for.
        .onChange(of: viewModel.ipInput) { _ in
            viewModel.lookupResult = nil
            viewModel.errorMessage = nil
        }
        .refreshable {
            if !viewModel.ipInput.isEmpty {
                await viewModel.queryIP()
            }
        }
        .navigationTitle("IP & ASN Lookup")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func performQuery() {
        isFieldFocused = false
        Task { await viewModel.queryIP() }
    }

    // MARK: - Identification

    @ViewBuilder
    private func identificationRows(result: IPLookupResult) -> some View {
        IconListRow(
            title: Text(verbatim: identificationTitle(result)),
            subtitle: identificationSubtitle(result),
            systemImage: AppSymbol.locationCircle
        ) {
            Button {
                copyToClipboard(result.ip, toast: "IP Copied")
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: LayoutSpacing.minTapTarget, minHeight: LayoutSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy IP Address")
        }
        .contextMenu {
            Button {
                copyToClipboard(result.ip, toast: "IP Copied")
            } label: {
                Label("Copy IP Address", systemImage: AppSymbol.copy)
            }
        }

        if let cloud = result.cloudProvider {
            LabeledContent {
                if result.isCloudflareAnycast {
                    CapsuleBadge("Cloudflare Edge", tone: .accent, systemImage: AppSymbol.boltShield)
                } else {
                    Text(verbatim: cloud)
                        .displayValue()
                }
            } label: {
                Text("Cloud Provider")
            }
        }
    }

    // MARK: - ASN

    @ViewBuilder
    private func asnRows(result: IPLookupResult) -> some View {
        if let asn = result.asn {
            LabeledValueRow(title: "ASN", value: asn, isTechnical: true)
        }
        if let org = result.org {
            LabeledValueRow(title: "Organization", value: org)
        }
    }

    // MARK: - Location

    @ViewBuilder
    private func geoRows(result: IPLookupResult) -> some View {
        if let country = result.country {
            LabeledValueRow(
                title: "Country",
                value: hasCountryFlag(result) ? "\(result.countryFlag) \(country)" : country
            )
        }
        if let region = result.region {
            LabeledValueRow(title: "Region / State", value: region)
        }
        if let city = result.city {
            LabeledValueRow(title: "City", value: city)
        }
        if let timezone = result.timezone {
            LabeledValueRow(title: "Timezone", value: timezone)
        }
        if let latitude = result.latitude, let longitude = result.longitude {
            LabeledValueRow(
                title: "Coordinates",
                value: "\(latitude.formatted(.number.precision(.fractionLength(4)))), \(longitude.formatted(.number.precision(.fractionLength(4))))",
                isTechnical: true
            )
        }
    }

    /// The flag is only shown for a real two-letter country code, never a globe stand-in.
    private func hasCountryFlag(_ result: IPLookupResult) -> Bool {
        result.countryCode?.count == 2
    }

    private func identificationTitle(_ result: IPLookupResult) -> String {
        hasCountryFlag(result) ? "\(result.countryFlag) \(result.ip)" : result.ip
    }

    /// Whatever location parts the provider returned, joined — a city without a country
    /// (or the reverse) is still shown instead of dropping both.
    private func identificationSubtitle(_ result: IPLookupResult) -> Text? {
        let parts = [result.city, result.region, result.country].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return Text(verbatim: parts.joined(separator: ", "))
    }

    private func hasGeoRows(_ result: IPLookupResult) -> Bool {
        result.country != nil || result.region != nil || result.city != nil
            || result.timezone != nil || (result.latitude != nil && result.longitude != nil)
    }
}
