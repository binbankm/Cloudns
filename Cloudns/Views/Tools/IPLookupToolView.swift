import SwiftUI

// MARK: - IPLookupToolView

/// IP lookup: location, ASN / organization and whether the address is Cloudflare's edge.
struct IPLookupToolView: View {
    @StateObject private var viewModel = IPLookupViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.ipInput.isEmpty {
                await viewModel.queryIP()
            }
        }) {
            ToolHeaderSection(
                tool: .ipLookup,
                detail: "Looks up an IP address's ASN, organization, and approximate geolocation."
            )
            UnifiedCardSection(title: "Target IP Address") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "e.g. 1.1.1.1 or 104.21.45.12",
                        text: $viewModel.ipInput,
                        systemImage: AppSymbol.locationCircle,
                        // IPv6 needs hex letters, which the numbers-and-punctuation pad lacks.
                        keyboard: .asciiCapable,
                        focus: $isFieldFocused,
                        onSubmit: performQuery
                    )
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: "Lookup IP Geolocation & ASN",
                        runningTitle: "Querying BGP & Geo…",
                        systemImage: AppSymbol.location,
                        isRunning: viewModel.isLoading,
                        isDisabled: viewModel.ipInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: performQuery
                    )
                }
            }
            .disabled(viewModel.isLoading)

            if viewModel.isLoading && viewModel.lookupResult == nil {
                DiagnosticToolLoadingSection(message: "Querying IP…")
            } else if let result = viewModel.lookupResult {
                UnifiedCardSection(title: "IP Identification") {
                    UnifiedCardGroup {
                        identificationRows(result: result)
                    }
                }
                if result.asn != nil || result.org != nil {
                    UnifiedCardSection(title: "Autonomous System (ASN)") {
                        UnifiedCardGroup {
                            asnRows(result: result)
                        }
                    }
                }
                if hasGeoRows(result) {
                    UnifiedCardSection(title: "Geographical Location") {
                        UnifiedCardGroup {
                            geoRows(result: result)
                        }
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
        .keyboardDismissible()
        // A result belongs to the address it was looked up for.
        .onChange(of: viewModel.ipInput) { _ in
            viewModel.lookupResult = nil
            viewModel.errorMessage = nil
        }
        .navigationTitle("IP / ASN")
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
            title: Text(verbatim: result.ip),
            systemImage: AppSymbol.locationCircle
        ) {
            Button {
                copyToClipboard(result.ip, toast: "IP Copied")
            } label: {
                // Same copy affordance as `ToolCopyValueRow` everywhere else.
                Image(systemName: AppSymbol.copy)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.tint)
                    .frame(minWidth: DesignTokens.Touch.minimum, minHeight: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy IP Address")
        }
        .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xxs)
        .contextMenu {
            Button {
                copyToClipboard(result.ip, toast: "IP Copied")
            } label: {
                Label("Copy IP Address", systemImage: AppSymbol.copy)
            }
        }

        if let cloud = result.cloudProvider, cloud != result.org || result.isCloudflareAnycast {
            UnifiedCardDivider()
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
            .unifiedCardRow()
        }
    }

    // MARK: - ASN

    @ViewBuilder
    private func asnRows(result: IPLookupResult) -> some View {
        if let asn = result.asn {
            LabeledValueRow(title: "ASN", value: asn, isTechnical: true)
        }
        if let org = result.org {
            if result.asn != nil {
                UnifiedCardDivider()
            }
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
            if result.country != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Region / State", value: region)
        }
        if let city = result.city {
            if result.country != nil || result.region != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "City", value: city)
        }
        if let timezone = result.timezone {
            if result.country != nil || result.region != nil || result.city != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Timezone", value: timezone)
        }
        if let latitude = result.latitude, let longitude = result.longitude {
            if result.country != nil || result.region != nil || result.city != nil || result.timezone != nil {
                UnifiedCardDivider()
            }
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

    private func hasGeoRows(_ result: IPLookupResult) -> Bool {
        result.country != nil || result.region != nil || result.city != nil
            || result.timezone != nil || (result.latitude != nil && result.longitude != nil)
    }
}
