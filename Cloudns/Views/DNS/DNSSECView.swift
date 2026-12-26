import SwiftUI

// MARK: - DNSSECView

// Apple HIG Compliant DNSSEC Status and DS Record Viewer (iOS 16.0+)

struct DNSSECView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel: DNSSECViewModel
    @Environment(\.themeAccent) private var themeAccent
    @State private var showingDisableConfirm = false

    init(zoneId: String, zoneName: String) {
        self.zoneId = zoneId
        self.zoneName = zoneName
        _viewModel = StateObject(wrappedValue: DNSSECViewModel(zoneId: zoneId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "Cryptographically sign DNS records to prevent spoofing for \(zoneName).")

            // MARK: - Protection Status

            Section {
                let status = viewModel.dnssec?.status ?? "disabled"

                IconListRow(
                    title: Text("DNSSEC Status"),
                    systemImage: AppSymbol.dnssec,
                    isActive: status == "active"
                ) {
                    if viewModel.dnssec == nil {
                        Text("Unknown")
                            .capsuleBadge(.neutral)
                    } else {
                        statusPill(for: status)
                    }
                }
                .disabled(viewModel.dnssec == nil)

                FeatureToggleRow(
                    title: "Enable DNSSEC", icon: AppSymbol.dnssec,
                    settingId: nil,
                    isOn: status == "active" || status == "pending",
                    isReady: viewModel.dnssec != nil
                ) { enabled in
                    if enabled {
                        Task { await viewModel.toggleDNSSEC() }
                    } else {
                        showingDisableConfirm = true
                    }
                }
            } header: {
                Text("Status")
            } footer: {
                FeatureFooter(text: "When enabled, Cloudflare generates DS records to be registered at your domain registrar.")
            }

            // MARK: - DS Records (if active/pending)

            if let dnssec = viewModel.dnssec, dnssec.status == "active" || dnssec.status == "pending" {
                Section(
                    header: HStack {
                        Text("DS Record Details")
                        Spacer()
                        Button {
                            let fullConfig = """
                            Zone: \(zoneName)
                            DS Record: \(dnssec.ds ?? "")
                            Digest: \(dnssec.digest ?? "")
                            Digest Type: \(dnssec.digest_type ?? "")
                            Algorithm: \(dnssec.algorithm ?? "")
                            Key Tag: \(dnssec.key_tag.map(String.init) ?? "")
                            Flags: \(dnssec.flags.map(String.init) ?? "")
                            Public Key: \(dnssec.public_key ?? "")
                            """
                            copyToClipboard(fullConfig, toast: "Configuration Copied")
                        } label: {
                            Label("Copy All", systemImage: AppSymbol.copy)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(themeAccent)
                        }
                    },
                    footer: FeatureFooter(text: "Add these DS record details to your domain registrar settings to complete verification.")
                ) {
                    dsFieldRow(label: "DS Record", value: dnssec.ds)
                    dsFieldRow(label: "Digest", value: dnssec.digest)
                    dsFieldRow(label: "Digest Type", value: dnssec.digest_type)
                    dsFieldRow(label: "Algorithm", value: dnssec.algorithm)
                    dsFieldRow(label: "Key Tag", value: dnssec.key_tag.map(String.init))
                    dsFieldRow(label: "Flags", value: dnssec.flags.map(String.init))
                    dsFieldRow(label: "Public Key", value: dnssec.public_key)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: viewModel.dnssec == nil && viewModel.isLoading,
            loadingMessage: "Loading DNSSEC Status…",
            error: viewModel.dnssec == nil ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchDNSSEC() } }
        )
        .refreshable {
            await viewModel.fetchDNSSEC()
        }
        .confirmationDialog("Turn Off", isPresented: $showingDisableConfirm, titleVisibility: .visible) {
            Button("Turn Off", role: .destructive) {
                Task { await viewModel.toggleDNSSEC() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("When enabled, Cloudflare generates DS records to be registered at your domain registrar.")
        }
        .navigationTitle("DNSSEC")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.fetchDNSSEC()
        }
    }

    @ViewBuilder
    private func statusPill(for status: String) -> some View {
        let tone: BadgeTone = switch status {
        case "active": .success
        case "pending": .warning
        default: .neutral
        }
        APIValueLabel.text(status)
            .capsuleBadge(tone)
    }

    @ViewBuilder
    private func dsFieldRow(label: String, value: String?) -> some View {
        if let val = value, !val.isEmpty {
            LabeledValueRow(title: LocalizedStringKey(label), value: val, isTechnical: true)
        }
    }
}
