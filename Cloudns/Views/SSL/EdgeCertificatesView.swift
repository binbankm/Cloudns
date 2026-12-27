import SwiftUI

// MARK: - EdgeCertificatesView

// Apple HIG Compliant Cloudflare Edge Certificates & Universal SSL (iOS 16.0+)

struct EdgeCertificatesView: View {
    let zoneId: String

    @StateObject private var viewModel = EdgeCertificatesViewModel()
    @State private var certToDelete: EdgeCertificateModel?
    @State private var showingDeleteConfirm = false
    @State private var showingUploadSheet = false
    @State private var showingDisableUniversalConfirm = false
    @ObservedObject private var planStore = ZonePlanStore.shared

    private var customCertificatesBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.customCertificates, tier: planStore.tier(for: zoneId))
    }

    var body: some View {
        certificateList
            .loadsZonePlan(zoneId)
    }

    @ViewBuilder
    private var certificateList: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchCertificates(zoneId: zoneId) }) {
            FeatureHintSection(summary: "Universal, ACM, and custom certificates")

            UnifiedCardSection(title: Text("Universal SSL"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Enable Universal SSL", icon: AppSymbol.certificate,
                        settingId: nil,
                        isOn: viewModel.isUniversalSSLEnabled,
                        isReady: viewModel.hasFetchedData
                    ) { newValue in
                        if newValue {
                            setUniversalSSL(true)
                        } else {
                            showingDisableUniversalConfirm = true
                        }
                    }
                }
            }, footer: {
                FeatureFooter(text: "Cloudflare signs and issues free SSL/TLS edge certificates for your domain and subdomains automatically.")
            })

            UnifiedCardSection {
                UnifiedCardGroup {
                    Button {
                        showingUploadSheet = true
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            IconListRow(
                                title: Text("Upload Custom Certificate"),
                                systemImage: AppSymbol.upload,
                                isActive: !customCertificatesBlocked
                            ) {
                                PlanBadge(feature: .customCertificates, zoneId: zoneId)
                            }
                            RowChevron()
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                    .disabled(customCertificatesBlocked)
                    UnifiedCardDivider()

                    NavigationLink {
                        OriginCertificatesView(zoneId: zoneId)
                    } label: {
                        HStack(spacing: DesignTokens.Spacing.md) {
                            IconListRow(
                                title: Text("Origin Certificates"),
                                subtitle: Text("Free on every plan. Encrypts traffic between Cloudflare and your origin server."),
                                systemImage: AppSymbol.originCertificate
                            )
                            RowChevron()
                        }
                        .unifiedCardRow()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("origin-certificates")
                }
            } footer: {
                FeatureFooter(text: "Custom certificates are available on Business and Enterprise plans (Business: 5 modern + 1 legacy).")
            }
            PlanAwareErrorSection(message: viewModel.certificates.isEmpty ? nil : viewModel.errorMessage)
            if viewModel.hasFetchedData && viewModel.certificates.isEmpty {
                UnifiedCardGroup {
                    InlineEmptyRow("No Edge Certificates")
                        .unifiedCardRow()
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Upload Custom Certificate", icon: AppSymbol.add, trailing: { EmptyView() }) {
                        showingUploadSheet = true
                    }
                }
            }

            if !viewModel.certificates.isEmpty {
                UnifiedCardSection(title: Text("Certificates (\(viewModel.certificates.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.certificates.enumerated()), id: \.element.id) { index, cert in
                            EdgeCertificateCardView(certificate: cert)
                                .unifiedCardRow()
                                .contextMenu {
                                    Button {
                                        copyToClipboard(cert.hosts.joined(separator: ", "), toast: "Certificate Hosts Copied")
                                    } label: {
                                        Label("Copy Hosts", systemImage: AppSymbol.copy)
                                    }

                                    Button {
                                        copyToClipboard(cert.id, toast: "Certificate ID Copied")
                                    } label: {
                                        Label("Copy Certificate ID", systemImage: AppSymbol.copy)
                                    }

                                    if cert.type.lowercased() != "universal" {
                                        Divider()

                                        Button(role: .destructive) {
                                            certToDelete = cert
                                            showingDeleteConfirm = true
                                            HapticManager.impact(.medium)
                                        } label: {
                                            Label("Delete Certificate", systemImage: AppSymbol.delete)
                                        }
                                    }
                                }
                                .accessibilityAction(named: Text("Delete Certificate")) {
                                    if cert.type.lowercased() != "universal" {
                                        certToDelete = cert
                                        showingDeleteConfirm = true
                                    }
                                }
                            if index < viewModel.certificates.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Certificates…",
            error: viewModel.certificates.isEmpty ? viewModel.errorMessage : nil,
            // No full-screen empty state: it would cover the Universal SSL switch,
            // upload and Origin Certificates rows above the (empty) list.
            isEmpty: false,
            onRetry: {
                Task { await viewModel.fetchCertificates(zoneId: zoneId) }
            }
        )
        .sheet(isPresented: $showingUploadSheet) {
            CustomCertificateUploadSheet(zoneId: zoneId, viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .navigationTitle("Edge Certificates")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete Certificate", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
            if let cert = certToDelete {
                Button("Delete Certificate", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteCertificate(zoneId: zoneId, cert: cert) }) {
                            ToastManager.shared.showSuccess("Certificate Deleted")
                            HapticManager.notification(.success)
                        }
                        certToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                certToDelete = nil
            }
        } message: {
            if let cert = certToDelete {
                Text("Are you sure you want to delete certificate for '\(cert.hosts.joined(separator: ", "))'?")
            }
        }
        .confirmationDialog("Universal SSL", isPresented: $showingDisableUniversalConfirm, titleVisibility: .visible) {
            Button("Disable", role: .destructive) { setUniversalSSL(false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Cloudflare signs and issues free SSL/TLS edge certificates for your domain and subdomains automatically.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchCertificates(zoneId: zoneId)
            }
        }
    }

    private func setUniversalSSL(_ enabled: Bool) {
        Task {
            if await viewModel.succeeded({ await viewModel.toggleUniversalSSL(zoneId: zoneId, enabled: enabled) }) {
                ToastManager.shared.showSuccess(
                    enabled ? LocalizedStringKey("Universal SSL Enabled") : LocalizedStringKey("Universal SSL Disabled")
                )
            }
        }
    }
}

// MARK: - EdgeCertificateCardView

struct EdgeCertificateCardView: View {
    let certificate: EdgeCertificateModel

    var iconName: String {
        switch certificate.type.lowercased() {
        case "universal": return AppSymbol.domain
        case "advanced": return AppSymbol.primary
        case "custom": return AppSymbol.customKey
        default: return AppSymbol.seal
        }
    }

    private var statusTone: BadgeTone {
        switch certificate.status.lowercased() {
        case "active": return .success
        case "pending", "pending_validation", "pending_issuance": return .warning
        case "expired", "revoked", "deleted": return .error
        default: return .neutral
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.iconText) {
                ListRowIcon(icon: iconName)
                APIValueLabel.text(certificate.type)
                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DesignTokens.Spacing.md)
                CapsuleBadge(
                    text: APIValueLabel.text(certificate.status),
                    tone: statusTone,
                    systemImage: statusTone.statusSymbol
                )
            }

            Divider()

            // Full card width (not indented under the header icon) so the label and
            // value columns have room for long hosts and IDs on a small iPhone.
            VStack(spacing: DesignTokens.Spacing.md) {
                CertificateHostsRows(label: "Hosts", hosts: certificate.hosts)
                CertificateDetailRow(label: "Issuer", text: certificate.issuer)
                CertificateDetailRow(label: "Signature", text: certificate.signature, isTechnical: true)
                CertificateDetailRow(
                    label: "Certificate ID",
                    text: certificate.id,
                    isTechnical: true,
                    truncatesMiddle: true,
                    copyValue: certificate.id,
                    copyToast: "Certificate ID Copied"
                )
                CertificateExpiryRow(
                    expiryDate: DateFormatters.parseISO8601(certificate.expiresOn),
                    rawValue: certificate.expiresOn
                )
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xxs)
    }
}
