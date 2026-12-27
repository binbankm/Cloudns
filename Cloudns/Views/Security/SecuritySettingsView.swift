import SwiftUI

// MARK: - SecuritySettingsView

/// Security feature page: Under Attack Mode, security level, challenge passage, browser check and
/// Bot Fight Mode.
struct SecuritySettingsView: View {
    let zoneId: String

    @StateObject private var viewModel = SecurityViewModel()
    @State private var showUnderAttackAlert = false

    private var isReady: Bool { viewModel.hasFetchedData && !viewModel.isLoading }
    private var isUnderAttack: Bool { viewModel.securityLevel == "under_attack" }

    /// The standard levels; "Under Attack" is switched with its own row but still shown here
    /// while active so the menu never displays an empty value.
    private var securityLevelOptions: [FeatureOption<String>] {
        var options = [
            FeatureOption(value: "essentially_off", title: "Essentially Off"),
            FeatureOption(value: "low", title: "Low"),
            FeatureOption(value: "medium", title: "Medium"),
            FeatureOption(value: "high", title: "High")
        ]
        if isUnderAttack {
            options.append(FeatureOption(value: "under_attack", title: "Under Attack Mode"))
        }
        return options
    }

    private var challengeTTLOptions: [FeatureOption<Int>] {
        var options = Self.challengeTTLPresets
        if !options.contains(where: { $0.value == viewModel.challengeTTL }) {
            options.append(FeatureOption(value: viewModel.challengeTTL, title: "\(viewModel.challengeTTL)s"))
            options.sort { $0.value < $1.value }
        }
        return options
    }

    private static let challengeTTLPresets: [FeatureOption<Int>] = [
        FeatureOption(value: 300, title: "5 mins"),
        FeatureOption(value: 900, title: "15 mins"),
        FeatureOption(value: 1800, title: "30 mins"),
        FeatureOption(value: 2700, title: "45 mins"),
        FeatureOption(value: 3600, title: "1 hour"),
        FeatureOption(value: 7200, title: "2 hours"),
        FeatureOption(value: 86400, title: "1 day"),
        FeatureOption(value: 31_536_000, title: "1 year")
    ]

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchSettings(zoneId: zoneId) }) {
            FeatureHintSection(
                summary: "Configure threat defense, visitor challenges, and bot protection.",
                detail: """
                Security level and challenge passage decide how often suspicious visitors see a challenge. \
                Turn on Under Attack Mode only during an active attack.
                """,
                learnMoreURL: CloudflareDocs.waf
            )

            PlanAwareErrorSection(message: viewModel.hasFetchedData ? viewModel.errorMessage : nil)

            UnifiedCardSection(title: Text("Emergency Defense"), trailing: { EmptyView() }, content: {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Under Attack Mode", icon: AppSymbol.flame,
                        settingId: "security_level", zoneId: zoneId,
                        isOn: isUnderAttack, isReady: isReady
                    ) { enabled in
                        if enabled {
                            showUnderAttackAlert = true
                        } else {
                            // Restore the level from before Under Attack (same key the zone
                            // header quick action uses), not a hard-coded "medium".
                            let key = "cloudns.quickActions.previousSecurityLevel.\(zoneId)"
                            let restore = UserDefaults.standard.string(forKey: key) ?? "medium"
                            viewModel.runWrite(successToast: "Under Attack Mode Disabled") {
                                await viewModel.updateSecurityLevel(zoneId: zoneId, level: restore)
                            }
                        }
                    }
                    // Red switch: this mode challenges every visitor, so its "on" state is a warning, not a theme accent.
                    .tint(StatusTone.error.fillColor)
                }
            }, footer: {
                FeatureFooter(text: "Under Attack Mode executes JS challenges for every visitor to stop active DDoS attacks.")
            })

            UnifiedCardSection(title: "Threat Defense Level") {
                UnifiedCardGroup {
                    FeaturePickerRow(
                        title: "Security Level", icon: AppSymbol.waf,
                        settingId: "security_level", zoneId: zoneId,
                        selection: viewModel.securityLevel, options: securityLevelOptions, isReady: isReady
                    ) { level in
                        viewModel.runWrite(successToast: "Security Level Updated") { await viewModel.updateSecurityLevel(zoneId: zoneId, level: level) }
                    }
                    UnifiedCardDivider()
                    FeaturePickerRow(
                        title: "Challenge Passage TTL", icon: AppSymbol.pending,
                        settingId: "challenge_ttl", zoneId: zoneId,
                        selection: viewModel.challengeTTL, options: challengeTTLOptions, isReady: isReady
                    ) { ttl in
                        viewModel.runWrite(successToast: "Challenge TTL Updated") { await viewModel.updateChallengeTTL(zoneId: zoneId, ttl: ttl) }
                    }
                    UnifiedCardDivider()
                    FeatureToggleRow(
                        title: "Browser Integrity Check", icon: AppSymbol.clientSide,
                        settingId: "browser_check", zoneId: zoneId,
                        isOn: viewModel.browserCheck, isReady: isReady
                    ) { isOn in
                        viewModel.runWrite(successToast: "Browser Integrity Check Updated") { await viewModel.updateBrowserCheck(zoneId: zoneId, isOn: isOn) }
                    }
                }
            }

            UnifiedCardSection(title: "Bot Defense") {
                UnifiedCardGroup {
                    FeatureToggleRow(
                        title: "Bot Fight Mode", icon: AppSymbol.cpu,
                        settingId: nil, zoneId: zoneId,
                        isOn: viewModel.botFightMode, isReady: isReady,
                        subtitle: Text("Super Bot Fight Mode on Pro and above"),
                        badge: PlanBadge(feature: .botFightMode, zoneId: zoneId)
                    ) { isOn in
                        viewModel.runWrite(successToast: "Bot Fight Mode Updated") { await viewModel.updateBotFightMode(zoneId: zoneId, isOn: isOn) }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Security Settings…",
            error: !viewModel.hasFetchedData && !viewModel.isLoading ? viewModel.errorMessage : nil,
            onRetry: { Task { await viewModel.fetchSettings(zoneId: zoneId) } }
        )
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings(zoneId: zoneId)
            }
        }
        .confirmationDialog("Enable Under Attack Mode?", isPresented: $showUnderAttackAlert, titleVisibility: .visible) {
            Button("Enable Under Attack Mode", role: .destructive) {
                HapticManager.notification(.warning)
                if viewModel.securityLevel != "under_attack" {
                    UserDefaults.standard.set(
                        viewModel.securityLevel,
                        forKey: "cloudns.quickActions.previousSecurityLevel.\(zoneId)"
                    )
                }
                viewModel.runWrite(successToast: "Under Attack Mode Enabled") { await viewModel.updateSecurityLevel(zoneId: zoneId, level: "under_attack") }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to enable Under Attack Mode? All visitors will receive challenge pages.")
        }
    }
}
