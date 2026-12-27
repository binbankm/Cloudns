import SwiftUI

// MARK: - CIDRCalculatorView

/// Subnet calculator for IPv4 and IPv6 CIDR blocks; recalculates as you type (no network access).
struct CIDRCalculatorView: View {
    @StateObject private var viewModel = CIDRCalculatorViewModel()
    @FocusState private var isFieldFocused: Bool

    private let presetCIDRs = [
        "192.168.1.0/24",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "104.16.0.0/12",
        "172.64.0.0/13",
        "1.1.1.0/24",
        "2606:4700::/32"
    ]

    var body: some View {
        UnifiedCardPage {
            ToolHeaderSection(
                tool: .cidrCalc,
                detail: "Calculates network bounds, usable hosts, netmasks, and the binary mask for IPv4 and IPv6 blocks."
            )
            UnifiedCardSection(title: "CIDR Notation / IP Subnet") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "192.168.1.0/24 or 2606:4700::/32",
                        text: $viewModel.cidrInput,
                        systemImage: AppSymbol.numberSquare,
                        // IPv6 needs hex letters, which the numbers-and-punctuation pad lacks.
                        keyboard: .asciiCapable,
                        focus: $isFieldFocused
                    ) {
                        isFieldFocused = false
                    }
                    .onChange(of: viewModel.cidrInput) { _ in
                        viewModel.calculateSubnet()
                    }
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    ToolPresetChips(presets: presetCIDRs, selected: viewModel.cidrInput) { preset in
                        viewModel.cidrInput = preset
                    }
                    .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xs)
                    if let error = viewModel.subnetError {
                        UnifiedCardDivider()
                        // Inline while typing, not a full error section for a half-typed block.
                        ToolStatusLine(tone: .warning, text: Text(verbatim: error))
                            .unifiedCardRow()
                    }
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: "Calculate Subnet",
                        systemImage: AppSymbol.Tool.cidr,
                        isDisabled: viewModel.cidrInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: calculate
                    )
                }
            }

            if let result = viewModel.subnetResult {
                UnifiedCardSection(title: "Subnet & Host Range") {
                    UnifiedCardGroup {
                        // A value row, not a badge: IPv6 host counts overflow a capsule.
                        LabeledValueRow(
                            title: "Usable Hosts Count",
                            value: result.totalUsableHosts,
                            isTechnical: true
                        )
                        UnifiedCardDivider()
                        calcRow(label: "Network Address", value: result.networkAddress)
                        UnifiedCardDivider()
                        calcRow(label: result.isIPv6 ? "Last Address" : "Broadcast Address", value: result.lastAddress)
                        UnifiedCardDivider()
                        calcRow(label: "Usable Host Range", value: result.usableHostRange)
                    }
                }

                UnifiedCardSection(title: "Masks & Network Properties") {
                    UnifiedCardGroup {
                        calcRow(label: "Subnet Netmask", value: result.netmask)
                        UnifiedCardDivider()
                        calcRow(label: "Wildcard Mask", value: result.wildcardMask)
                        UnifiedCardDivider()
                        calcRow(label: "IP Class / Type", value: localizedClass(result.ipClass))
                    }
                }

                UnifiedCardSection(title: "Binary Bitmask") {
                    UnifiedCardGroup {
                        ToolMonospacedPreviewRow(text: result.binaryMask, emptyText: "No binary mask.")
                        if !result.binaryMask.isEmpty {
                            UnifiedCardDivider()
                            FeatureButtonRow(
                                title: "Copy Binary Mask",
                                icon: AppSymbol.copy,
                                trailing: { EmptyView() }
                            ) {
                                copyToClipboard(result.binaryMask, toast: "Binary Mask Copied")
                            }
                        }
                    }
                }
            } else if viewModel.subnetError == nil {
                ToolEmptyHint(text: "Enter a CIDR block, or tap an example, to see its network and host range.")
            }
        }
        .navigationTitle("CIDR Calc")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDismissible()
        .task {
            viewModel.calculateSubnet()
        }
    }

    private func calculate() {
        isFieldFocused = false
        viewModel.calculateSubnet()
    }

    /// Long-press copies the value (shared `LabeledValueRow` behavior).
    private func calcRow(label: LocalizedStringKey, value: String) -> some View {
        LabeledValueRow(title: label, value: value, isTechnical: true)
    }

    /// The calculator returns English class/type names; map the known ones to localized
    /// strings instead of showing them verbatim in every language.
    private func localizedClass(_ raw: String) -> String {
        switch raw {
        case "Class A": return String(localized: "Class A")
        case "Class B": return String(localized: "Class B")
        case "Class C": return String(localized: "Class C")
        case "Class D (Multicast)": return String(localized: "Class D (Multicast)")
        case "Class E (Experimental)": return String(localized: "Class E (Experimental)")
        case "Unspecified": return String(localized: "Unspecified")
        case "Loopback": return String(localized: "Loopback")
        case "Multicast": return String(localized: "Multicast")
        case "Link-Local": return String(localized: "Link-Local")
        case "Unique Local": return String(localized: "Unique Local")
        case "Global Unicast": return String(localized: "Global Unicast")
        case "Reserved": return String(localized: "Reserved")
        default: return raw
        }
    }
}
