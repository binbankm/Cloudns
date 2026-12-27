import LocalAuthentication
import SwiftUI

struct AppLockSettingsView: View {
    @AppStorage(AppStorageKey.isAppLockEnabled) private var isAppLockEnabled = false
    @AppStorage(AppStorageKey.autoLockTimeout) private var autoLockTimeout = 0
    @ObservedObject private var authManager = AppAuthManager.shared
    @State private var isVerifying = false

    private let timeoutOptions: [(title: LocalizedStringKey, seconds: Int)] = [
        ("Immediately", 0),
        ("After 1 minute", 60),
        ("After 2 minutes", 120),
        ("After 5 minutes", 300),
        ("After 30 minutes", 1800)
    ]

    var body: some View {
        UnifiedCardPage {
            // MARK: - Biometric Requirement Toggle

            UnifiedCardSection(content: {
                UnifiedCardGroup {
                    // The switch flips only after biometric verification succeeds; until then the
                    // row keeps showing the current state.
                    FeatureToggleRow(
                        title: toggleTitleKey,
                        icon: toggleSymbol,
                        settingId: nil,
                        isOn: isAppLockEnabled,
                        // Disabled while a prompt is up, so rapid taps cannot stack prompts.
                        isReady: !isVerifying && authManager.isDeviceAuthAvailable,
                        // The switch keeps its old position until verification succeeds; the
                        // subtitle says why nothing has moved yet.
                        subtitle: isVerifying ? Text("Verifying…") : nil
                    ) { newValue in
                        Task { @MainActor in
                            isVerifying = true
                            defer { isVerifying = false }
                            let reason = newValue
                                ? String(localized: "Verify your identity to enable App Lock.")
                                : String(localized: "Verify your identity to disable App Lock.")
                            let success = await authManager.verifyBiometrics(reason: reason)
                            if success {
                                isAppLockEnabled = newValue
                                if newValue {
                                    authManager.isUnlocked = true
                                }
                            }
                        }
                    }
                }
            }, footer: {
                // The toggle title already names the unlock method; the footer
                // only appears when device authentication is unavailable.
                if !authManager.isDeviceAuthAvailable {
                    FeatureFooter(
                        text: "Device authentication is not available. Set a device passcode to use App Lock."
                    )
                }
            })

            // MARK: - Auto-Lock Options (Only shown when Enabled)

            if isAppLockEnabled {
                UnifiedCardSection(title: "Auto-Lock") {
                    UnifiedCardGroup {
                        ForEach(Array(timeoutOptions.enumerated()), id: \.element.seconds) { index, option in
                            if index > 0 {
                                UnifiedCardDivider()
                            }
                            // No glyph per option: five identical clocks said nothing.
                            // The indent puts titles on the toggle label's line instead.
                            SelectionOptionRow(
                                title: Text(option.title),
                                isSelected: autoLockTimeout == option.seconds
                            ) {
                                autoLockTimeout = option.seconds
                            }
                            .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                            .unifiedCardRow()
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
        .animation(DesignTokens.Motion.standard, value: isAppLockEnabled)
        .onAppear { authManager.checkBiometry() }
        .navigationTitle("App Lock")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var toggleTitleKey: LocalizedStringKey {
        switch authManager.biometryType {
        case .faceID:
            return "Require Face ID"
        case .touchID:
            return "Require Touch ID"
        default:
            return "Require Passcode"
        }
    }

    private var toggleSymbol: String {
        switch authManager.biometryType {
        case .faceID:
            return AppSymbol.faceID
        case .touchID:
            return AppSymbol.touchID
        default:
            return AppSymbol.appLock
        }
    }
}

#Preview {
    NavigationStack {
        AppLockSettingsView()
    }
}
