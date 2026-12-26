import SwiftUI

// MARK: - TunnelDetailView

// Apple HIG Compliant Cloudflare Zero Trust Tunnel Inspector & Ingress Rules

struct TunnelDetailView: View {
    let accountId: String
    let tunnel: CFTunnel
    @StateObject private var viewModel: TunnelDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showingAddIngressSheet = false
    @State private var showingDeleteAlert = false
    @State private var isTokenRevealed = false
    @State private var ingressIndexToDelete: Int?
    @State private var showingDeleteIngressAlert = false

    init(accountId: String, tunnel: CFTunnel) {
        self.accountId = accountId
        self.tunnel = tunnel
        _viewModel = StateObject(wrappedValue: TunnelDetailViewModel(accountId: accountId, tunnel: tunnel))
    }

    var body: some View {
        contentView
            .navigationTitle(tunnel.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddIngressSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Add Hostname Rule")
                }
            }
            .sheet(isPresented: $showingAddIngressSheet) {
                AddIngressRuleSheetView(viewModel: viewModel)
            }
            .confirmationDialog("Delete Tunnel", isPresented: $showingDeleteAlert, titleVisibility: .visible) {
                Button("Delete '\(tunnel.name)'", role: .destructive) {
                    Task {
                        let success = await viewModel.deleteTunnel()
                        if success {
                            ToastManager.shared.showSuccess("Tunnel Deleted")
                            HapticManager.notification(.success)
                            dismiss()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to permanently delete tunnel '\(tunnel.name)'? Any active connections will be terminated.")
            }
            .confirmationDialog("Delete Ingress Rule", isPresented: $showingDeleteIngressAlert, titleVisibility: .visible) {
                if let idx = ingressIndexToDelete {
                    Button("Delete Rule", role: .destructive) {
                        Task {
                            if await viewModel.succeeded({ await viewModel.deleteIngressRule(at: idx) }) {
                                ToastManager.shared.showSuccess("Ingress Rule Deleted")
                                HapticManager.notification(.success)
                            }
                            ingressIndexToDelete = nil
                        }
                    }
                }
                Button("Cancel", role: .cancel) {
                    ingressIndexToDelete = nil
                }
            } message: {
                Text("Are you sure you want to delete this hostname routing rule?")
            }
            .refreshable {
                await viewModel.fetchConfiguration()
            }
            .task {
                if !viewModel.hasFetchedData {
                    await viewModel.fetchConfiguration()
                }
            }
    }

    private func ingressTitle(_ rule: TunnelIngressRule) -> Text {
        if let host = rule.hostname, !host.isEmpty {
            if let path = rule.path, !path.isEmpty {
                return Text(verbatim: host + path)
            }
            return Text(verbatim: host)
        }
        return Text("Catch-all Fallback")
    }

    private var statusTone: StatusTone {
        switch tunnel.status?.lowercased() {
        case "healthy": return .success
        case "degraded": return .warning
        case "down": return .error
        default: return .inactive
        }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.tunnel,
                    title: tunnel.name,
                    badges: [
                        tunnel.status.flatMap { $0.isEmpty ? nil : $0 }.map {
                            HeaderBadge(
                                verbatim: APIValueLabel.string($0),
                                style: .status(statusTone)
                            )
                        } ?? HeaderBadge("Unknown", style: .neutral)
                    ]
                )
                .cardListRow()
            }

            InlineLoadStatusSection(
                isLoading: viewModel.isLoading,
                hasFetchedData: viewModel.hasFetchedData,
                errorMessage: viewModel.errorMessage
            ) {
                Task { await viewModel.fetchConfiguration() }
            }

            // MARK: - Overview

            Section("Tunnel Overview") {
                LabeledValueRow(title: "UUID", value: tunnel.id, isTechnical: true)
            }

            // MARK: - Connector Token / Install Command

            if let token = viewModel.token, !token.isEmpty {
                Section {
                    HStack {
                        Button {
                            let cmd = "cloudflared tunnel run --token \(token)"
                            copyToClipboard(cmd, toast: "Install Command Copied")
                        } label: {
                            HStack(spacing: 12) {
                                ListRowIcon(icon: AppSymbol.terminal)
                                Text(isTokenRevealed ? "cloudflared tunnel run --token \(token)" : "cloudflared tunnel run --token ••••••••")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.primary)
                                    .lineLimit(isTokenRevealed ? 3 : 1)
                                Spacer()
                                Image(systemName: AppSymbol.copy)
                                    .font(.caption)
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticManager.impact(.light)
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isTokenRevealed.toggle()
                            }
                        } label: {
                            Image(systemName: isTokenRevealed ? AppSymbol.conceal : AppSymbol.reveal)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .hoverEffect(.highlight)
                        .accessibilityLabel(isTokenRevealed ? Text("Hide token") : Text("Reveal token"))
                    }
                } header: {
                    Text("Connector Token")
                } footer: {
                    FeatureFooter(text: "Run this command on your server or container to attach cloudflared to this tunnel.")
                }
            }

            // MARK: - Ingress Public Routing Rules

            Section {
                if viewModel.ingressRules.isEmpty {
                    InlineEmptyRow("No public ingress hostnames configured.")
                } else {
                    ForEach(Array(viewModel.ingressRules.enumerated()), id: \.offset) { index, rule in
                        IconListRow(
                            title: ingressTitle(rule),
                            subtitle: rule.service.map { Text(verbatim: $0) },
                            systemImage: rule.hostname?.isEmpty == false ? AppSymbol.domain : AppSymbol.forwardCircle,
                            isActive: rule.hostname?.isEmpty == false
                        )
                        .contextMenu {
                            if let host = rule.hostname {
                                Button {
                                    copyToClipboard(host, toast: "Hostname Copied")
                                } label: {
                                    Label("Copy Hostname", systemImage: AppSymbol.copy)
                                }
                            }
                            if let svc = rule.service {
                                Button {
                                    copyToClipboard(svc, toast: "Origin Service Copied")
                                } label: {
                                    Label("Copy Origin Service", systemImage: AppSymbol.copy)
                                }
                            }

                            if rule.hostname != nil {
                                Divider()

                                Button(role: .destructive) {
                                    ingressIndexToDelete = index
                                    showingDeleteIngressAlert = true
                                    HapticManager.impact(.medium)
                                } label: {
                                    Label("Delete Ingress Rule", systemImage: AppSymbol.delete)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if rule.hostname != nil {
                                ConfirmDeleteSwipeButton {
                                    ingressIndexToDelete = index
                                    showingDeleteIngressAlert = true
                                    HapticManager.impact(.medium)
                                }
                            }
                        }
                    }
                }
            } header: {
                Text("Public Hostnames / Ingress (\(viewModel.ingressRules.count))")
            } footer: {
                FeatureFooter(text: "Traffic arriving at these public hostnames will be routed to your local private services.")
            }

            // MARK: - Connectors

            Section {
                if let error = viewModel.connectorsError {
                    PlanAwareErrorSection.Row(message: error)
                    FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                        Task { await viewModel.fetchConnectors() }
                    }
                } else if viewModel.connectors.isEmpty {
                    InlineEmptyRow("No connectors are running for this tunnel. Start cloudflared with the tunnel token to connect it.")
                } else {
                    ForEach(viewModel.connectors) { connector in
                        TunnelConnectorRowView(connector: connector)
                    }
                }
            } header: {
                Text("Connectors (\(viewModel.connectors.count))")
            } footer: {
                if !viewModel.connectors.isEmpty {
                    FeatureFooter(text: "\(viewModel.activeConnectionCount) active edge connections")
                }
            }

            // MARK: - Danger Zone

            Section(header: Text("Danger Zone")) {
                FeatureDestructiveRow(title: "Delete Tunnel", icon: AppSymbol.delete) {
                    HapticManager.impact(.medium)
                    showingDeleteAlert = true
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

// MARK: - TunnelConnectorRowView

/// One cloudflared connector with the Cloudflare data centers it is connected to.
private struct TunnelConnectorRowView: View {
    let connector: TunnelConnector

    private var activeConns: [TunnelConnection] {
        (connector.conns ?? []).filter { $0.isPendingReconnect != true }
    }

    private var originIp: String? {
        connector.conns?.first(where: { $0.originIp != nil })?.originIp
    }

    private var detailLine: String {
        let version = (connector.version ?? connector.conns?.first?.clientVersion).map { "cloudflared v\($0)" }
        return [version, connector.arch].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        IconListRow(
            title: originIp.map { Text(verbatim: $0) } ?? Text("Connector"),
            subtitle: detailLine.isEmpty ? nil : Text(verbatim: detailLine),
            systemImage: AppSymbol.network
        ) {
            if !activeConns.isEmpty {
                // Cap the colo chips so they cannot squeeze the connector title.
                HStack(spacing: 4) {
                    ForEach(Array(activeConns.prefix(2))) { conn in
                        if let colo = conn.coloName {
                            Text(verbatim: colo.uppercased()).capsuleBadge(.accent)
                        }
                    }
                    if activeConns.count > 2 {
                        Text(verbatim: "+\(activeConns.count - 2)").capsuleBadge(.neutral)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - AddIngressRuleSheetView (Inlined & Cohesive)

struct AddIngressRuleSheetView: View {
    @ObservedObject var viewModel: TunnelDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var hostname = ""
    @State private var path = ""
    @State private var service = "http://localhost:8080"
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Public Hostname", text: $hostname,
                        prompt: "sub.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)

                    LabeledFormField(
                        title: "Path (Optional)", text: $path,
                        prompt: "/api", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.next)
                } footer: {
                    FeatureFooter(text: "Incoming requests to this public domain and path will route through the tunnel.")
                }

                Section {
                    LabeledFormField(
                        title: "Internal Origin Service", text: $service,
                        prompt: "http://localhost:8080", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                } footer: {
                    FeatureFooter(
                        text: "Service URL accessible from where cloudflared is running, e.g. http://localhost:3000, tcp://192.168.1.100:22"
                    )
                }
            }
            .keyboardDismissible()
            .navigationTitle("Add Ingress Rule")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            let success = await viewModel.addIngressRule(
                                hostname: hostname.trimmingCharacters(in: .whitespaces),
                                path: path.isEmpty ? nil : path.trimmingCharacters(in: .whitespaces),
                                service: service.trimmingCharacters(in: .whitespaces)
                            )
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Ingress Rule Added")
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(
                        hostname.trimmingCharacters(in: .whitespaces).isEmpty
                            || service.trimmingCharacters(in: .whitespaces).isEmpty || isSaving
                    )
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
