import SwiftUI

// MARK: - ZoneHeaderSection

/// Top of the zone page: domain name, status / plan / setup chips, nameservers that copy on tap
/// and the four quick actions (purge everything, Development Mode, Under Attack, pause Cloudflare).
struct ZoneHeaderSection: View {
    let zone: Zone
    /// Plan name for the chip; "Unknown Plan" when it can't be determined (never assumed Free).
    let planLabel: String
    @StateObject private var model: ZoneQuickActionsViewModel
    @State private var confirmPurge = false
    @State private var confirmPause = false

    init(zone: Zone, planLabel: String) {
        self.zone = zone
        self.planLabel = planLabel
        _model = StateObject(wrappedValue: ZoneQuickActionsViewModel(
            zoneId: zone.id,
            paused: zone.paused,
            developmentMode: zone.developmentMode.map { $0 > 0 }
        ))
    }

    var body: some View {
        UnifiedCardSection {
            ResourceHeaderCard(
                systemImage: nil,
                title: zone.name,
                badges: badges,
                copyValuesTitle: "Nameservers",
                copyValues: (zone.nameServers ?? []).map { HeaderCopyValue(value: $0, copiedToast: "Nameserver Copied") },
                actions: actions
            )
            .disabled(model.busy != nil)
        } footer: {
            // Only relevant while the mode is on; a permanent footer read like a warning.
            if model.underAttack == true {
                FeatureFooter(text: "Turning off Under Attack Mode restores the security level that was set before.")
            }
        }
        .task { await model.load() }
        .confirmationDialog("Purge everything from the cache?", isPresented: $confirmPurge, titleVisibility: .visible) {
            Button("Purge Everything", role: .destructive) {
                Task { await model.purgeEverything() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Visitors get fresh content from your origin until the cache fills again.")
        }
        .confirmationDialog(
            model.paused ? "Resume Cloudflare for this domain?" : "Pause Cloudflare for this domain?",
            isPresented: $confirmPause,
            titleVisibility: .visible
        ) {
            Button(model.paused ? "Resume" : "Pause", role: model.paused ? nil : .destructive) {
                Task { await model.togglePause() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.paused
                ? "Traffic goes through Cloudflare again."
                : "Traffic goes straight to your origin, without Cloudflare's security and performance features.")
        }
    }

    private var badges: [HeaderBadge] {
        var result = [HeaderBadge(verbatim: APIValueLabel.string(zone.status), style: .status(statusTone))]
        // An unknown plan is not information; a standard ("full") setup is the
        // default. Only chips that change what the user would do stay.
        if planLabel != PlanTier.unknown.displayName {
            result.append(HeaderBadge(verbatim: planLabel, style: .accent))
        }
        if let type = zone.type, type.lowercased() != "full" {
            result.append(HeaderBadge(verbatim: APIValueLabel.string(type, kind: .zoneSetupType), style: .neutral))
        }
        return result
    }

    private var statusTone: StatusTone {
        switch zone.status.lowercased() {
        case "active": return .success
        case "pending", "initializing": return .warning
        case "moved", "deleted": return .error
        default: return .inactive
        }
    }

    private var actions: [HeaderAction] {
        [
            HeaderAction(id: "action-purge", title: "Purge Cache", systemImage: AppSymbol.purge, isBusy: model.busy == .purge) {
                confirmPurge = true
            },
            HeaderAction(
                id: "action-development-mode",
                title: "Development Mode",
                systemImage: AppSymbol.developmentMode,
                isBusy: model.busy == .developmentMode,
                state: model.developmentMode
            ) {
                Task { await model.toggleDevelopmentMode() }
            },
            // Danger: drawn in the fixed red, never the theme color.
            HeaderAction(
                id: "action-under-attack",
                title: "Under Attack Mode",
                systemImage: AppSymbol.securityAlert,
                role: .destructive,
                isBusy: model.busy == .underAttack,
                state: model.underAttack
            ) {
                Task { await model.toggleUnderAttack() }
            },
            HeaderAction(
                id: "action-pause-cloudflare",
                title: "Pause Cloudflare",
                systemImage: AppSymbol.paused,
                isBusy: model.busy == .pause,
                state: model.paused
            ) {
                confirmPause = true
            }
        ]
    }
}
