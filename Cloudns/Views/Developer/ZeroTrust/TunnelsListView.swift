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
        UnifiedCardPage(onRefresh: { await viewModel.fetchTunnels() }) {
            FeatureHintSection(summary: "Secure internal server ingress")
            if !viewModel.tunnels.isEmpty {
                UnifiedCardSection(title: "Tunnels (\(viewModel.tunnels.count))") {
                    UnifiedCardRows(items: viewModel.tunnels) { tunnel in
                        NavigationLink {
                            TunnelDetailView(accountId: accountId, tunnel: tunnel)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                TunnelRowView(tunnel: tunnel)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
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
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Cloudflare Tunnels…",
            isEmpty: viewModel.hasFetchedData && viewModel.tunnels.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Tunnels Configured",
            emptySystemImage: AppSymbol.tunnel,
            emptyDescription: "You haven't connected any Cloudflare Zero Trust Tunnels (cloudflared) in this account yet.",
            emptyActionTitle: "Create Tunnel",
            emptyAction: { showingCreateTunnelSheet = true },
            errorMessage: viewModel.tunnels.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchTunnels() } }
        )
        .keyboardDismissible()
        .navigationTitle("Cloudflare Tunnels")
        .navigationBarTitleDisplayMode(.inline)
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
                .sheetPageBackground()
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
            subtitle: createdText,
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
            }
        }
    }

    private var createdText: Text? {
        guard let created = tunnel.createdAt, let date = DateFormatters.parseISO8601(created) else { return nil }
        return Text("Created \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - CreateTunnelSheetView (Inlined & Cohesive)

struct CreateTunnelSheetView: View {
    @ObservedObject var viewModel: TunnelsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var tunnelName = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: tunnelName) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        tunnelName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Tunnel Name", text: $tunnelName,
                            prompt: "my-tunnel", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    FeatureFooter(text: "Name your Zero Trust Cloudflare Tunnel (e.g. home-server-tunnel).")
                }
                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Tunnel")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard !isCreating else { return }
                        isCreating = true
                        errorMessage = nil
                        Task {
                            let success = await viewModel.createTunnel(name: trimmedName)
                            if success {
                                ToastManager.shared.showSuccess("Tunnel Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } else {
                                errorMessage = viewModel.errorMessage
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(trimmedName.isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }
}
