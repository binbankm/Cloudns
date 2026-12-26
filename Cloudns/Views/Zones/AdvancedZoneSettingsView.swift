import SwiftUI

// MARK: - AdvancedZoneSettingsView

/// Advanced feature page: pause Cloudflare on the site and the danger zone for removing it.
struct AdvancedZoneSettingsView: View {
    let zoneId: String
    let zoneName: String

    @StateObject private var viewModel: AdvancedZoneSettingsViewModel
    @State private var showDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss

    init(zoneId: String, zoneName: String, initialPaused: Bool) {
        self.zoneId = zoneId
        self.zoneName = zoneName
        _viewModel = StateObject(wrappedValue: AdvancedZoneSettingsViewModel(zoneId: zoneId, initialPaused: initialPaused))
    }

    var body: some View {
        List {
            FeatureHintSection(
                summary: "Advanced zone controls, bypass settings, and zone deletion for \(zoneName).",
                detail: """
                Pausing sends visitors straight to your origin without Cloudflare's protection or cache. \
                Removing the site deletes its Cloudflare configuration.
                """
            )

            Section {
                FeatureToggleRow(
                    title: "Pause Cloudflare on Site", icon: AppSymbol.pause,
                    settingId: nil, zoneId: zoneId,
                    isOn: viewModel.isPaused, isReady: !viewModel.isUpdatingPause
                ) { paused in
                    if paused {
                        HapticManager.warning()
                    }
                    Task { await viewModel.setPaused(paused) }
                }
            } header: {
                Text("Pause Cloudflare")
            } footer: {
                FeatureFooter(text: "Directly route traffic to your origin server, bypassing Cloudflare's security and caching proxy.")
            }

            Section {
                FeatureDestructiveRow(
                    title: "Remove Site from Cloudflare", icon: AppSymbol.delete,
                    isRunning: viewModel.isDeleting
                ) {
                    showDeleteConfirmation = true
                }
            } header: {
                Text("Danger Zone")
            } footer: {
                FeatureFooter(text: "Removing this zone will permanently delete all its DNS records, firewall rules, and certificates from Cloudflare.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove Site from Cloudflare", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("Remove \(zoneName)", role: .destructive) {
                Task {
                    if await viewModel.deleteZone() {
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to remove \(zoneName) from Cloudflare? This action is permanent and cannot be undone.")
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        ), actions: {
            Button("OK", role: .cancel) {}
        }, message: {
            Text(verbatim: CloudflareErrorPresenter.present(viewModel.errorMessage ?? "").summary)
        })
    }
}
