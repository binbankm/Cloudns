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
        List {
            // MARK: - Biometric Requirement Toggle

            Section {
                // The switch flips only after biometric verification succeeds; until then the
                // row keeps showing the current state.
                FeatureToggleRow(
                    title: toggleTitleKey,
                    icon: toggleSymbol,
                    settingId: nil,
                    isOn: isAppLockEnabled,
                    // Disabled while a prompt is up, so rapid taps cannot stack prompts.
                    isReady: !isVerifying,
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
            } footer: {
                FeatureFooter(text: footerText)
            }

            // MARK: - Auto-Lock Options (Only shown when Enabled)

            if isAppLockEnabled {
                Section {
                    ForEach(timeoutOptions, id: \.seconds) { option in
                        // The clock glyph puts these titles on the same line as the toggle
                        // label above, instead of starting at the card edge.
                        SelectionOptionRow(
                            title: Text(option.title),
                            systemImage: AppSymbol.clock,
                            isSelected: autoLockTimeout == option.seconds
                        ) {
                            autoLockTimeout = option.seconds
                        }
                    }
                } header: {
                    Text("Auto-Lock")
                }
            }
        }
        .listStyle(.insetGrouped)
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
            return AppSymbol.lockShield
        }
    }

    private var footerText: LocalizedStringKey {
        switch authManager.biometryType {
        case .faceID:
            return "Unlock the app using Face ID."
        case .touchID:
            return "Unlock the app using Touch ID."
        default:
            return "Unlock the app using Passcode."
        }
    }
}

#Preview {
    NavigationStack {
        AppLockSettingsView()
    }
}
