import SwiftUI

// MARK: - EdgeCertificatesView

// Apple HIG Compliant Cloudflare Edge Certificates & Universal SSL (iOS 16.0+)

struct EdgeCertificatesView: View {
    let zoneId: String

    @StateObject private var viewModel = EdgeCertificatesViewModel()
    @State private var searchText = ""
    @State private var certToDelete: EdgeCertificateModel?
    @State private var showingDeleteConfirm = false
    @State private var showingUploadSheet = false
    @ObservedObject private var planStore = ZonePlanStore.shared

    private var customCertificatesBlocked: Bool {
        CloudflareFeatureCatalog.isBlocked(.customCertificates, tier: planStore.tier(for: zoneId))
    }

    private var displayedCertificates: [EdgeCertificateModel] {
        if searchText.isEmpty { return viewModel.certificates }
        return viewModel.certificates.filter {
            $0.hosts.joined(separator: " ").localizedStandardContains(searchText) ||
                $0.issuer.localizedStandardContains(searchText) ||
                $0.type.localizedStandardContains(searchText)
        }
    }

    var body: some View {
        certificateList
            .loadsZonePlan(zoneId)
    }

    @ViewBuilder
    private var certificateList: some View {
        List {
            FeatureHintSection(summary: "Universal, ACM, and custom certificates")

            Section(
                header: Text("Universal SSL"),
                footer: FeatureFooter(text: "Cloudflare signs and issues free SSL/TLS edge certificates for your domain and subdomains automatically.")
            ) {
                FeatureToggleRow(
                    title: "Enable Universal SSL", icon: AppSymbol.certificate,
                    settingId: nil,
                    isOn: viewModel.isUniversalSSLEnabled,
                    isReady: viewModel.hasFetchedData
                ) { newValue in
                    Task {
                        if await viewModel.succeeded({ await viewModel.toggleUniversalSSL(zoneId: zoneId, enabled: newValue) }) {
                            ToastManager.shared.showSuccess(
                                newValue ? LocalizedStringKey("Universal SSL Enabled") : LocalizedStringKey("Universal SSL Disabled")
                            )
                        }
                    }
                }
            }

            Section {
                Button {
                    showingUploadSheet = true
                } label: {
                    IconListRow(
                        title: Text("Upload Custom Certificate"),
                        systemImage: AppSymbol.upload,
                        isActive: !customCertificatesBlocked
                    ) {
                        PlanBadge(feature: .customCertificates, zoneId: zoneId)
                    }
                }
                .disabled(customCertificatesBlocked)

                NavigationLink {
                    OriginCertificatesView(zoneId: zoneId)
                } label: {
                    IconListRow(
                        title: Text("Origin Certificates"),
                        subtitle: Text("Free on every plan. Encrypts traffic between Cloudflare and your origin server."),
                        systemImage: AppSymbol.lockShield
                    )
                }
                .accessibilityIdentifier("origin-certificates")
            } header: {
                Text("Certificates")
            } footer: {
                FeatureFooter(text: "Custom certificates are available on Business and Enterprise plans (Business: 5 modern + 1 legacy).")
            }

            if viewModel.hasFetchedData && viewModel.certificates.isEmpty && searchText.isEmpty {
                Section {
                    InlineEmptyRow("No Edge Certificates")
                }
            }

            if !displayedCertificates.isEmpty {
                Section(header: Text("Active Certificates (\(displayedCertificates.count))")) {
                    ForEach(displayedCertificates) { cert in
                        EdgeCertificateCardView(certificate: cert)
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                if cert.type.lowercased() != "universal" {
                                    ConfirmDeleteSwipeButton {
                                        certToDelete = cert
                                        showingDeleteConfirm = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDismissible()
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Certificates"
        )
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Certificates…",
            error: viewModel.certificates.isEmpty ? viewModel.errorMessage : nil,
            // No full-screen empty state: it would cover the Universal SSL switch,
            // upload and Origin Certificates rows above the (empty) list.
            isEmpty: false,
            searchQuery: (viewModel.hasFetchedData && displayedCertificates.isEmpty && !searchText.isEmpty) ? searchText : nil,
            onRetry: {
                Task { await viewModel.fetchCertificates(zoneId: zoneId) }
            }
        )
        .refreshable {
            await viewModel.fetchCertificates(zoneId: zoneId)
        }
        .sheet(isPresented: $showingUploadSheet) {
            CustomCertificateUploadSheet(zoneId: zoneId, viewModel: viewModel)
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
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchCertificates(zoneId: zoneId)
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
        case "custom": return AppSymbol.personKey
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
        VStack(alignment: .leading, spacing: LayoutSpacing.grid) {
            IconListRow(
                title: APIValueLabel.text(certificate.type),
                systemImage: iconName
            ) {
                CapsuleBadge(
                    text: APIValueLabel.text(certificate.status),
                    tone: statusTone,
                    systemImage: statusTone.statusSymbol
                )
            }

            Divider()

            // Full card width (not indented under the header icon) so the label and
            // value columns have room for long hosts and IDs on a small iPhone.
            VStack(spacing: LayoutSpacing.grid) {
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
        .padding(.vertical, 2)
    }
}
