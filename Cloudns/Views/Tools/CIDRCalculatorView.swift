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
        List {
            ToolHeaderSection(
                tool: .cidrCalc,
                detail: "Calculates usable IP host addresses, network broadcast bounds, netmasks & binary bitmasks."
            )
            Section {
                ToolQueryField(
                    prompt: "192.168.1.0/24 or 2606:4700::/32",
                    text: $viewModel.cidrInput,
                    systemImage: AppSymbol.numberSquare,
                    keyboard: .numbersAndPunctuation,
                    focus: $isFieldFocused
                ) {
                    isFieldFocused = false
                }
                .onChange(of: viewModel.cidrInput) { _ in
                    viewModel.calculateSubnet()
                }
                ToolPresetChips(presets: presetCIDRs, selected: viewModel.cidrInput) { preset in
                    viewModel.cidrInput = preset
                }
                ToolRunButton(
                    title: "CIDR Calculator",
                    systemImage: AppSymbol.Tool.cidr,
                    isDisabled: viewModel.cidrInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: calculate
                )
            } header: {
                Text("CIDR Notation / IP Subnet")
            }

            if let result = viewModel.subnetResult {
                Section("Subnet & Host Range") {
                    LabeledContent {
                        CapsuleBadge(text: Text("\(result.totalUsableHosts) Hosts"), tone: .accent)
                    } label: {
                        Text("Usable Hosts Count")
                    }

                    calcRow(label: "Network Address", value: result.networkAddress)
                    calcRow(label: result.isIPv6 ? "Last Address" : "Broadcast Address", value: result.lastAddress)
                    calcRow(label: "Usable Host Range", value: result.usableHostRange)
                }

                Section("Masks & Network Properties") {
                    calcRow(label: "Subnet Netmask", value: result.netmask)
                    calcRow(label: "Wildcard Mask", value: result.wildcardMask)
                    calcRow(label: "Prefix Length", value: "/\(result.prefixLength)")
                    calcRow(label: "IP Class / Type", value: result.ipClass)
                }

                Section("Binary Bitmask") {
                    ToolCopyValueRow(value: result.binaryMask, toast: "Binary Mask Copied")
                }
            } else if let error = viewModel.subnetError {
                ToolErrorSection(message: error)
            } else {
                ToolEmptyHint(text: "Enter a CIDR block, or tap an example, to see its network and host range.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("CIDR Calculator")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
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
}
