import SwiftUI

// MARK: - CertInspectToolView

/// SSL/TLS inspector: validity, chain, negotiated cipher and SANs of the certificate a host
/// actually presents.
struct CertInspectToolView: View {
    @StateObject private var viewModel = CertInspectViewModel()
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        UnifiedCardPage(onRefresh: {
            if !viewModel.domainInput.isEmpty {
                await viewModel.inspectCert()
            }
        }) {
            ToolHeaderSection(
                tool: .certInspect,
                detail: "Reads the certificate chain a host presents, with expiry, SANs, and the negotiated TLS parameters."
            )
            UnifiedCardSection(title: "Host / Domain") {
                UnifiedCardGroup {
                    ToolQueryField(
                        prompt: "example.com or hostname",
                        text: $viewModel.domainInput,
                        systemImage: AppSymbol.Tool.certificate,
                        focus: $isFieldFocused,
                        onSubmit: performInspect
                    )
                    .diagnosticToolRow()
                    UnifiedCardDivider()
                    ToolRunButton(
                        title: "Inspect SSL/TLS Certificate",
                        runningTitle: "Inspecting Handshake…",
                        systemImage: AppSymbol.certificate,
                        isRunning: viewModel.isLoading,
                        isDisabled: viewModel.domainInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        action: performInspect
                    )
                }
            }
            .disabled(viewModel.isLoading)

            if viewModel.isLoading && viewModel.certDetails == nil {
                DiagnosticToolLoadingSection(message: "Inspecting SSL Certificate…")
            } else if let details = viewModel.certDetails {
                UnifiedCardSection(title: "Certificate Validity") {
                    UnifiedCardGroup {
                        validityRows(details: details)
                    }
                }
                if !details.chainNames.isEmpty {
                    UnifiedCardSection(title: Text("Certificate Chain Hierarchy (\(details.chainNames.count))")) {
                        UnifiedCardGroup {
                            chainRows(details: details)
                        }
                    }
                }
                if hasCryptoRows(details) {
                    UnifiedCardSection(title: "Cryptographic Parameters") {
                        UnifiedCardGroup {
                            cryptoRows(details: details)
                        }
                    }
                }
                if !details.sans.isEmpty {
                    UnifiedCardSection(title: Text("Subject Alternative Names (\(details.sans.count))")) {
                        UnifiedCardGroup {
                            ForEach(Array(details.sans.enumerated()), id: \.offset) { index, san in
                                if index > 0 {
                                    UnifiedCardDivider()
                                }
                                ToolCopyValueRow(
                                    value: san,
                                    systemImage: AppSymbol.domain,
                                    toast: "SAN Copied",
                                    copyMenuTitle: "Copy Domain"
                                )
                                .diagnosticToolRow()
                            }
                        }
                    }
                }
            } else if let error = viewModel.errorMessage {
                ToolErrorSection(message: error)
            } else if !viewModel.isLoading {
                ToolEmptyHint(text: "Enter a host to check its certificate's expiry, issuer chain and cipher.")
            }
        }
        .keyboardDismissible()
        // A certificate belongs to the host it was read from.
        .onChange(of: viewModel.domainInput) { _ in
            viewModel.certDetails = nil
            viewModel.errorMessage = nil
        }
        .navigationTitle("SSL Check")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func performInspect() {
        isFieldFocused = false
        Task { await viewModel.inspectCert() }
    }

    // MARK: - Validity

    @ViewBuilder
    private func validityRows(details: SSLCertDetails) -> some View {
        if let from = details.validFrom, let until = details.validUntil, until > from {
            ToolMeterRow(
                title: validityTitle(details: details),
                subtitle: nil,
                systemImage: AppSymbol.certificate,
                tone: validityTone(details: details),
                progress: validityProgress(from: from, until: until)
            ) {
                if details.isCloudflareEdge {
                    CapsuleBadge("Cloudflare Edge", tone: .accent)
                }
            }
        } else {
            IconListRow(
                title: validityTitle(details: details),
                subtitle: nil,
                systemImage: AppSymbol.certificate,
                tone: validityTone(details: details)
            ) {
                if details.isCloudflareEdge {
                    CapsuleBadge("Cloudflare Edge", tone: .accent)
                }
            }
            .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xxs)
        }

        UnifiedCardDivider()
        // The handshake accepts any certificate so it can be inspected; this row is
        // the system trust verdict for the chain that was presented.
        IconListRow(
            title: trustTitle(details: details),
            subtitle: details.trustFailureReason.map { Text(verbatim: $0) },
            systemImage: details.trustStatus == .trusted ? AppSymbol.verified : AppSymbol.warning,
            tone: trustTone(details: details)
        )
        .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xxs)

        UnifiedCardDivider()
        LabeledValueRow(title: "Host", value: details.host, isTechnical: true)

        // The chain and SAN sections below already name the leaf; only show the
        // common name when it appears in neither.
        if let commonName = details.commonName,
           !details.chainNames.contains(commonName),
           !details.sans.contains(commonName) {
            UnifiedCardDivider()
            LabeledValueRow(title: "Common Name", value: commonName, isTechnical: true)
        }
        if let issuer = details.issuer {
            UnifiedCardDivider()
            LabeledValueRow(title: "Issuer", value: issuer)
        }
        if let validFrom = details.validFrom {
            UnifiedCardDivider()
            LabeledValueRow(
                title: "Valid From",
                value: validFrom.displayFormatted(date: .abbreviated, time: .shortened),
                isTechnical: true
            )
        }
        if let validUntil = details.validUntil {
            UnifiedCardDivider()
            LabeledValueRow(
                title: "Valid Until",
                value: validUntil.displayFormatted(date: .abbreviated, time: .shortened),
                isTechnical: true
            )
        }
        if let serialNumber = details.serialNumber {
            UnifiedCardDivider()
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
        // Trust has its own row below; this headline is only about validity.
        // (Tone still turns red for an untrusted chain, so it never reads healthy.)
        if let days = details.validityDaysRemaining {
            return Text("\(days) Days Remaining")
        }
        return Text("Validity Unknown")
    }

    private func trustTitle(details: SSLCertDetails) -> Text {
        switch details.trustStatus {
        case .trusted:
            return Text("Trusted")
        case .untrusted:
            return Text("Not Trusted")
        case .unknown:
            return Text("Trust Unknown")
        }
    }

    private func trustTone(details: SSLCertDetails) -> StatusTone {
        switch details.trustStatus {
        case .trusted:
            return .success
        case .untrusted:
            return .error
        case .unknown:
            return .warning
        }
    }

    private func validityTone(details: SSLCertDetails) -> StatusTone {
        if details.isExpired || details.isNotYetValid || details.trustStatus == .untrusted {
            return .error
        }
        guard let days = details.validityDaysRemaining else { return .warning }
        // Green requires a chain that actually validates for this host.
        if days > 30 {
            return details.trustStatus == .trusted ? .success : .warning
        }
        return days > 7 ? .warning : .error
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
            if index > 0 {
                UnifiedCardDivider()
            }
            IconListRow(
                title: Text(verbatim: name),
                subtitle: Text(role.title),
                systemImage: role.icon
            )
            .diagnosticToolRow(verticalPadding: DesignTokens.Spacing.xxs)
            .contextMenu {
                Button {
                    copyToClipboard(name, toast: "CA Name Copied")
                } label: {
                    Label("Copy Certificate Name", systemImage: AppSymbol.copy)
                }
            }
        }
    }

    /// Leaf first. Servers normally present intermediates without the root, so a presented
    /// certificate is never claimed to be the root authority.
    private func chainRole(_ index: Int, count: Int) -> (icon: String, title: LocalizedStringKey) {
        if index == 0 { return (AppSymbol.leaf, "Leaf / Server Certificate") }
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
            .unifiedCardRow()
        }
        if let cipher = details.cipherSuite {
            if details.protocolNegotiated != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Cipher Suite", value: cipher, isTechnical: true)
        }
        if let key = details.keyTypeAndBits {
            if details.protocolNegotiated != nil || details.cipherSuite != nil {
                UnifiedCardDivider()
            }
            LabeledValueRow(title: "Key Algorithm", value: key)
        }
    }
}
