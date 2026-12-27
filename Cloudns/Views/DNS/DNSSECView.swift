import SwiftUI

// MARK: - DNSSECView

// Apple HIG Compliant DNSSEC Status and DS Record Viewer (iOS 16.0+)

struct DNSSECView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel: DNSSECViewModel
    @State private var showingDisableConfirm = false

    init(zoneId: String, zoneName: String) {
        self.zoneId = zoneId
        self.zoneName = zoneName
        _viewModel = StateObject(wrappedValue: DNSSECViewModel(zoneId: zoneId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchDNSSEC() }) {
            FeatureHintSection(summary: "Cryptographically sign DNS records to prevent spoofing for \(zoneName).")

            // MARK: - Protection Status

            UnifiedCardSection(title: Text("Status"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    let status = viewModel.dnssec?.status ?? "disabled"

                    // One row: the switch is the state, the status (active / pending / …)
                    // rides as its subtitle instead of a second row repeating the icon.
                    FeatureToggleRow(
                        title: "Enable DNSSEC", icon: AppSymbol.dnssec,
                        settingId: nil,
                        isOn: status == "active" || status == "pending",
                        isReady: viewModel.dnssec != nil && !viewModel.isLoading,
                        subtitle: viewModel.dnssec == nil ? Text("Unknown") : APIValueLabel.text(status)
                    ) { enabled in
                        if enabled {
                            Task { await viewModel.toggleDNSSEC() }
                        } else {
                            showingDisableConfirm = true
                        }
                    }
                }
            }, footer: {
                FeatureFooter(text: "When enabled, Cloudflare generates DS records to be registered at your domain registrar.")
            })

            // MARK: - DS Records (if active/pending)

            if let dnssec = viewModel.dnssec, dnssec.status == "active" || dnssec.status == "pending" {
                let fields: [(label: String, value: String)] = [
                    ("DS Record", dnssec.ds), ("Digest", dnssec.digest),
                    ("Digest Type", dnssec.digest_type), ("Algorithm", dnssec.algorithm),
                    ("Key Tag", dnssec.key_tag.map(String.init)),
                    ("Flags", dnssec.flags.map(String.init)),
                    ("Public Key", dnssec.public_key)
                ].compactMap { label, value in
                    value.flatMap { $0.isEmpty ? nil : (label: label, value: $0) }
                }
                UnifiedCardSection(title: Text("DS Record Details"), trailing: { EmptyView() }, content: {
                    UnifiedCardGroup {
                        ForEach(fields, id: \.label) { field in
                            dsFieldRow(label: field.label, value: field.value)
                            UnifiedCardDivider()
                        }
                        FeatureButtonRow(title: "Copy All", icon: AppSymbol.copy, trailing: { EmptyView() }) {
                            let fullConfig = (["Zone: \(zoneName)"] + fields
                                .map { "\($0.label): \($0.value)" })
                                .joined(separator: "\n")
                            copyToClipboard(fullConfig, toast: "Configuration Copied")
                        }
                    }
                }, footer: {
                    FeatureFooter(text: "Add these DS record details to your domain registrar settings to complete verification.")
                })
            }
        }
        .listState(
            isLoading: viewModel.dnssec == nil && viewModel.isLoading,
            loadingMessage: "Loading DNSSEC Status…",
            error: viewModel.dnssec == nil ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchDNSSEC() } }
        )
        .confirmationDialog("Turn Off", isPresented: $showingDisableConfirm, titleVisibility: .visible) {
            Button("Turn Off", role: .destructive) {
                Task { await viewModel.toggleDNSSEC() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove the DS record at your registrar first, or DNS resolution may fail.")
        }
        .navigationTitle("DNSSEC")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.fetchDNSSEC()
        }
    }
}

private extension DNSSECView {
    /// DS values (digest, public key) are long hex/base64: label above value,
    /// full card width, instead of a right-aligned column wrapping into a
    /// narrow tower. Tap copies the single value.
    func dsFieldRow(label: String, value: String) -> some View {
        Button {
            copyToClipboard(value, toast: "Copied")
        } label: {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.md) {
                    Text(LocalizedStringKey(label))
                        .font(DesignTokens.Typography.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: DesignTokens.Spacing.md)
                    Image(systemName: AppSymbol.copy)
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.medium))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
                Text(verbatim: value)
                    .font(DesignTokens.Typography.footnote.monospaced())
                    .foregroundStyle(.primary)
                    .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .unifiedCardRow()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(label)))
        .accessibilityHint(Text("Double-tap to copy"))
    }
}
