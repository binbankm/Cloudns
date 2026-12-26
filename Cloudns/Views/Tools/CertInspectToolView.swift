import SwiftUI

// MARK: - CertInspectToolView

/// SSL/TLS inspector: validity, chain, negotiated cipher and SANs of the certificate a host
/// actually presents.
struct CertInspectToolView: View {
    @StateObject private var viewModel = CertInspectViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        List {
            ToolHeaderSection(
                tool: .certInspect,
                detail: "Inspects remote SSL/TLS certificate validity, expiration, intermediate trust chain & cryptographic cipher suites."
            )
            Section {
                ToolQueryField(
                    prompt: "example.com or hostname",
                    text: $viewModel.domainInput,
                    systemImage: AppSymbol.Tool.certificate,
                    focus: $isFieldFocused,
                    onSubmit: performInspect
                )
                ToolRunButton(
                    title: "Inspect SSL/TLS Certificate",
                    runningTitle: "Inspecting Handshake…",
                    systemImage: AppSymbol.certificate,
                    isRunning: viewModel.isLoading,
                    isDisabled: viewModel.domainInput.trimmingCharacters(in: .whitespaces).isEmpty,
                    action: performInspect
                )
            } header: {
                Text("Host / Domain")
            }

            if viewModel.isLoading && viewModel.certDetails == nil {
                Section {
                    ToolLoadingRow(message: "Inspecting SSL Certificate…")
                }
            } else if let details = viewModel.certDetails {
                Section("Certificate Validity") {
                    validityRows(details: details)
                }
                if !details.chainNames.isEmpty {
                    Section("Certificate Chain Hierarchy (\(details.chainNames.count))") {
                        chainRows(details: details)
                    }
                }
                if hasCryptoRows(details) {
                    Section("Cryptographic Parameters") {
                        cryptoRows(details: details)
                    }
                }
                if !details.sans.isEmpty {
                    Section("Subject Alternative Names (\(details.sans.count))") {
                        ForEach(details.sans, id: \.self) { san in
                            ToolCopyValueRow(
                                value: san,
                                systemImage: AppSymbol.domain,
                                toast: "SAN Copied",
                                copyMenuTitle: "Copy Domain"
                            )
                        }
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a host to check its certificate's expiry, issuer chain and cipher.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            if !viewModel.domainInput.isEmpty {
                await viewModel.inspectCert()
            }
        }
        .navigationTitle("SSL Certificate Inspector")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func performInspect() {
        isFieldFocused = false
        Task { await viewModel.inspectCert() }
    }

    // MARK: - Validity

    @ViewBuilder
    private func validityRows(details: SSLCertDetails) -> some View {
        IconListRow(
            title: validityTitle(details: details),
            subtitle: Text("Validity Status"),
            systemImage: AppSymbol.certificate,
            tone: validityTone(details: details)
        ) {
            if details.isCloudflareEdge {
                CapsuleBadge("Cloudflare Edge", tone: .accent)
            }
        }

        if let from = details.validFrom, let until = details.validUntil, until > from {
            ProgressView(value: validityProgress(from: from, until: until))
                .tint(validityTone(details: details).fillColor)
                .accessibilityHidden(true)
        }

        if let commonName = details.commonName {
            LabeledValueRow(title: "Common Name", value: commonName, isTechnical: true)
        }
        if let issuer = details.issuer {
            LabeledValueRow(title: "Issuer", value: issuer)
        }
        if let validFrom = details.validFrom {
            LabeledValueRow(
                title: "Valid From",
                value: validFrom.displayFormatted(date: .abbreviated, time: .shortened),
                isTechnical: true
            )
        }
        if let validUntil = details.validUntil {
            LabeledValueRow(
                title: "Valid Until",
                value: validUntil.displayFormatted(date: .abbreviated, time: .shortened),
                isTechnical: true
            )
        }
        if let serialNumber = details.serialNumber {
            LabeledValueRow(title: "Serial Number", value: serialNumber, isTechnical: true)
        }
    }

    private func validityTitle(details: SSLCertDetails) -> Text {
        if details.isExpired {
            return Text("Expired")
        }
        if details.isNotYetValid {
            return Text("Not Yet Valid")
        }
        if let days = details.validityDaysRemaining {
            return Text("\(days) Days Remaining")
        }
        return Text(verbatim: details.host)
    }

    private func validityTone(details: SSLCertDetails) -> StatusTone {
        if details.isExpired || details.isNotYetValid {
            return .error
        }
        guard let days = details.validityDaysRemaining else { return .warning }
        return days > 30 ? .success : (days > 7 ? .warning : .error)
    }

    /// Fraction of the validity period still remaining.
    private func validityProgress(from: Date, until: Date) -> Double {
        let remaining = until.timeIntervalSinceNow / until.timeIntervalSince(from)
        return min(1, max(0, remaining))
    }

    // MARK: - Chain

    @ViewBuilder
    private func chainRows(details: SSLCertDetails) -> some View {
        ForEach(Array(details.chainNames.enumerated()), id: \.offset) { index, name in
            let role = chainRole(index, count: details.chainNames.count)
            IconListRow(
                title: Text(verbatim: name),
                subtitle: Text(role.title),
                systemImage: role.icon
            )
            .contextMenu {
                Button {
                    copyToClipboard(name, toast: "CA Name Copied")
                } label: {
                    Label("Copy Certificate Name", systemImage: AppSymbol.copy)
                }
            }
        }
    }

    /// Leaf first; the last certificate is only called the root when a full chain was presented.
    private func chainRole(_ index: Int, count: Int) -> (icon: String, title: LocalizedStringKey) {
        if index == 0 { return (AppSymbol.leaf, "Leaf / Server Certificate") }
        if index == count - 1, count >= 3 { return (AppSymbol.lock, "Root Authority") }
        return (AppSymbol.link, "Intermediate CA")
    }

    // MARK: - Crypto

    private func hasCryptoRows(_ details: SSLCertDetails) -> Bool {
        details.protocolNegotiated != nil || details.cipherSuite != nil || details.keyTypeAndBits != nil
    }

    @ViewBuilder
    private func cryptoRows(details: SSLCertDetails) -> some View {
        if let proto = details.protocolNegotiated {
            LabeledContent {
                CapsuleBadge(verbatim: proto, tone: .accent)
            } label: {
                Text("Negotiated Protocol")
            }
        }
        if let cipher = details.cipherSuite {
            LabeledValueRow(title: "Cipher Suite", value: cipher, isTechnical: true)
        }
        if let key = details.keyTypeAndBits {
            LabeledValueRow(title: "Key Algorithm", value: key)
        }
    }
}
