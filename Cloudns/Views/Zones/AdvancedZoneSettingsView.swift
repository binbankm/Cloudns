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
        UnifiedCardPage {
            PlanAwareErrorSection(message: viewModel.errorMessage)

            UnifiedCardSection(content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Pause Cloudflare on Site", icon: AppSymbol.pause,
                        settingId: nil, zoneId: zoneId,
                        isOn: viewModel.isPaused, isReady: !viewModel.isUpdatingPause && !viewModel.isDeleting
                    ) { paused in
                        if paused {
                            HapticManager.warning()
                        }
                        Task { await viewModel.setPaused(paused) }
                    }
                }
            }, footer: {
                FeatureFooter(text: "Directly route traffic to your origin server, bypassing Cloudflare's security and caching proxy.")
            })

            UnifiedCardSection(title: Text("Danger Zone"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    FeatureDestructiveRow(
                        title: "Remove Site from Cloudflare", icon: AppSymbol.delete,
                        isRunning: viewModel.isDeleting
                    ) {
                        showDeleteConfirmation = true
                    }
                    .disabled(viewModel.isUpdatingPause)
                }
            }, footer: {
                FeatureFooter(text: "Removing this zone will permanently delete all its DNS records, firewall rules, and certificates from Cloudflare.")
            })
        }
        .task { await viewModel.refreshPaused() }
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
    }
}
