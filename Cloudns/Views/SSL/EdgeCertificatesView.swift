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

            Section(footer: FeatureFooter(text: "Custom certificates are available on Business and Enterprise plans (Business: 5 modern + 1 legacy).")) {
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
            }

            Section(footer: FeatureFooter(text: "Free on every plan. Encrypts traffic between Cloudflare and your origin server.")) {
                NavigationLink {
                    OriginCertificatesView(zoneId: zoneId)
                } label: {
                    IconListRow("Origin Certificates", systemImage: AppSymbol.lockShield)
                }
                .accessibilityIdentifier("origin-certificates")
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
        .scrollDismissesKeyboard(.interactively)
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
        VStack(alignment: .leading, spacing: 8) {
            IconListRow(
                title: APIValueLabel.text(certificate.type),
                systemImage: iconName
            ) {
                APIValueLabel.text(certificate.status)
                    .capsuleBadge(statusTone)
            }

            VStack(alignment: .leading, spacing: 6) {
                LabeledValueRow(
                    title: "Hosts",
                    value: certificate.hosts.joined(separator: ", "),
                    isTechnical: true
                )
                LabeledValueRow(title: "Issuer", value: certificate.issuer)
                LabeledValueRow(title: "Signature", value: certificate.signature, isTechnical: true)

                HStack {
                    Text(verbatim: certificate.id)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    expiryDateView(for: certificate.expiresOn)
                }
            }
            .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func expiryDateView(for dateStr: String) -> some View {
        if let date = DateFormatters.parseISO8601(dateStr) {
            if date < Date() {
                Text("Expired: \(date.displayFormatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(StatusTone.error.textColor)
            } else {
                Text("Expires: \(date.displayFormatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if !dateStr.isEmpty {
            Text("Expires: \(dateStr)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
