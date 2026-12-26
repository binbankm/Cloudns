import SwiftUI

// MARK: - TunnelsListView

// Apple HIG Compliant Cloudflare Zero Trust Tunnels Overview

struct TunnelsListView: View {
    let accountId: String
    @StateObject private var viewModel: TunnelsViewModel
    @State private var showingCreateTunnelSheet = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: TunnelsViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "Secure internal server ingress")
            if !viewModel.filteredTunnels.isEmpty {
                Section {
                    ForEach(viewModel.filteredTunnels) { tunnel in
                        NavigationLink {
                            TunnelDetailView(accountId: accountId, tunnel: tunnel)
                        } label: {
                            TunnelRowView(tunnel: tunnel)
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(tunnel.id, toast: "Tunnel ID Copied")
                            } label: {
                                Label("Copy Tunnel ID", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(tunnel.name, toast: "Tunnel Name Copied")
                            } label: {
                                Label("Copy Tunnel Name", systemImage: AppSymbol.copy)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Cloudflare Tunnels…",
            isEmpty: viewModel.hasFetchedData && viewModel.tunnels.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Tunnels Configured",
            emptySystemImage: AppSymbol.tunnel,
            emptyDescription: "You haven't connected any Cloudflare Zero Trust Tunnels (cloudflared) in this account yet.",
            emptyActionTitle: "Create Tunnel",
            emptyAction: { showingCreateTunnelSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.tunnels.isEmpty && viewModel.filteredTunnels.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.tunnels.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchTunnels() } }
        )
        .scrollDismissesKeyboard(.interactively)
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Tunnels"
        )
        .navigationTitle("Cloudflare Tunnels")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.fetchTunnels() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateTunnelSheet = true
                } label: { Image(systemName: AppSymbol.add) }
                    .accessibilityLabel("Create Tunnel")
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingCreateTunnelSheet) {
            CreateTunnelSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchTunnels()
            }
        }
        .onAppear {
            if viewModel.hasFetchedData {
                Task { await viewModel.fetchTunnels() }
            }
        }
    }
}

// MARK: - TunnelRowView (Inlined & Cohesive)

struct TunnelRowView: View {
    let tunnel: CFTunnel

    private var isHealthy: Bool {
        tunnel.status?.lowercased() == "healthy"
    }

    var body: some View {
        IconListRow(
            title: Text(verbatim: tunnel.name),
            subtitle: Text("ID: \(tunnel.id)"),
            systemImage: AppSymbol.tunnel,
            isActive: isHealthy
        ) {
            if isHealthy {
                Text("Healthy").capsuleBadge(.success)
            } else if let status = tunnel.status, !status.isEmpty {
                APIValueLabel.text(status).capsuleBadge(
                    status.lowercased() == "down" ? .error
                        : (status.lowercased() == "degraded" ? .warning : .neutral)
                )
            } else {
                // No status returned: unknown, never guessed as inactive.
                Text("Unknown").capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - CreateTunnelSheetView (Inlined & Cohesive)

struct CreateTunnelSheetView: View {
    @ObservedObject var viewModel: TunnelsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var tunnelName = ""
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Tunnel Name", text: $tunnelName,
                        prompt: "my-tunnel", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Name your Zero Trust Cloudflare Tunnel (e.g. home-server-tunnel).")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Tunnel")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            let success = await viewModel.createTunnel(name: tunnelName.trimmingCharacters(in: .whitespaces))
                            if success {
                                ToastManager.shared.showSuccess("Tunnel Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(tunnelName.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
