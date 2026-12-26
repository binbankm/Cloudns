import SwiftUI

// MARK: - SettingsView

/// The Settings tab in four groups — Account, Appearance, Security & Data, About — with Log Out
/// and the version at the bottom. Rows show an outline icon, the name and the current value;
/// rows that leave the app end in the external-link arrow, rows that open a page in a chevron.
struct SettingsView: View {
    @AppStorage(AppStorageKey.isAppLockEnabled) private var isAppLockEnabled = false
    @AppStorage(AppStorageKey.themePreference) private var themePreference = "system"
    @AppStorage(AppStorageKey.hapticsEnabled) private var hapticsEnabled = true
    @Environment(\.openURL) private var openURL

    @State private var showingLogoutAlert = false
    @State private var showingClearCacheAlert = false
    @ObservedObject private var cacheManager = CacheManager.shared
    @ObservedObject private var iconManager = AppIconManager.shared
    @ObservedObject private var themeManager = ThemeManager.shared
    @ObservedObject private var authManager = AppAuthManager.shared

    var body: some View {
        NavigationStack {
            List {
                SettingsAccountSection()
                appearanceSection
                securitySection
                aboutSection

                Section {
                    FeatureDestructiveRow(title: "Log Out", icon: AppSymbol.logout) {
                        showingLogoutAlert = true
                    }
                } footer: {
                    SettingsVersionFooter()
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .task {
                await cacheManager.calculateCacheSize()
            }
            .confirmationDialog("Clear Local Cache", isPresented: $showingClearCacheAlert, titleVisibility: .visible) {
                Button("Clear Local Cache", role: .destructive) {
                    Task {
                        await cacheManager.clearAllCaches()
                        // Show the size that is really left, not the manager's assumed zero.
                        await cacheManager.calculateCacheSize()
                        ToastManager.shared.showSuccess("Local Cache Cleared")
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to clear cached network responses and temporary storage?")
            }
            .confirmationDialog("Log Out", isPresented: $showingLogoutAlert, titleVisibility: .visible) {
                Button("Log Out of All Accounts", role: .destructive) {
                    AccountManager.shared.logoutAll()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to log out of your Cloudflare account?")
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            // Selectable values use the theme color; displayed values stay gray (MenuValueStyle).
            // The row names the choice itself, not the section it sits in ("Appearance").
            FeaturePickerRow(
                title: "Color Scheme", icon: AppSymbol.appearance,
                settingId: nil, selection: themePreference,
                options: [
                    FeatureOption(value: "system", title: "Follow System"),
                    FeatureOption(value: "light", title: "Light"),
                    FeatureOption(value: "dark", title: "Dark")
                ],
                identifier: "settings-\(AppSymbol.appearance)"
            ) { themePreference = $0 }

            FeatureTrailingLinkRow(
                title: "Theme Color", icon: AppSymbol.theme,
                identifier: "settings-\(AppSymbol.theme)",
                trailing: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(themeManager.currentColor.color)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(themeManager.currentColor.displayName)
                            .displayValue()
                    }
                },
                destination: { ThemeColorPickerView() }
            )

            FeatureLinkRow(
                title: "App Icon", icon: AppSymbol.appBadge,
                value: Text(iconManager.currentIcon.displayName),
                identifier: "settings-\(AppSymbol.appBadge)"
            ) {
                AppIconPickerView()
            }

            // Language follows the system per-app setting (Settings › Cloudns › Language),
            // so SwiftUI text, view-model strings, dates and widgets always agree.
            SettingsExternalRow(
                icon: AppSymbol.domain, title: "Language",
                value: Text(AppLanguageInfo.currentDisplayName),
                hint: "Opens the system Settings app to change the app language"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }

            FeatureToggleRow(
                title: "Haptic Feedback", icon: AppSymbol.haptics,
                settingId: nil, isOn: hapticsEnabled,
                identifier: "settings-\(AppSymbol.haptics)"
            ) { hapticsEnabled = $0 }
        } header: {
            Text("Appearance")
        }
    }

    // MARK: - Security & data

    private var securitySection: some View {
        Section {
            FeatureLinkRow(
                title: "App Lock", icon: authManager.biometryIcon,
                value: Text(isAppLockEnabled ? LocalizedStringKey("On") : LocalizedStringKey("Off")),
                identifier: "settings-\(authManager.biometryIcon)"
            ) {
                AppLockSettingsView()
            }

            FeatureButtonRow(
                title: "Clear Local Cache", icon: AppSymbol.cache,
                identifier: "settings-\(AppSymbol.cache)",
                trailing: {
                    if cacheManager.isCalculating {
                        ProgressView()
                    } else {
                        Text(cacheManager.formattedCacheSize)
                            .displayValue()
                    }
                }
            ) {
                HapticManager.impact(.medium)
                showingClearCacheAlert = true
            }
        } header: {
            Text("Security & Data")
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            FeatureLinkRow(
                title: "System Status", icon: AppSymbol.antenna,
                identifier: "settings-\(AppSymbol.antenna)"
            ) {
                CloudflareStatusView()
            }

            // Only when a placed widget really has a problem; the details live in Feedback & Diagnostics.
            // The warning badge carries the state, so the row title names the destination like
            // every other row instead of reading as an alert.
            if WidgetSharingReport.current().needsAttention {
                FeatureTrailingLinkRow(
                    title: "Widget Diagnostics", icon: AppSymbol.widgets,
                    identifier: "settings-\(AppSymbol.widgets)",
                    trailing: {
                        CapsuleBadge(
                            "Needs Attention", tone: .warning,
                            systemImage: StatusTone.warning.symbol
                        )
                    },
                    destination: { FeedbackView() }
                )
                .accessibilityIdentifier("settings-widget-attention")
            }

            FeatureLinkRow(
                title: "Feedback & Diagnostics", icon: AppSymbol.emailBadge,
                identifier: "settings-\(AppSymbol.emailBadge)"
            ) {
                FeedbackView()
            }

            SettingsExternalRow(icon: AppSymbol.codeTags, title: "GitHub Repository") {
                openURL(AppLinks.repository)
            }

            SettingsExternalRow(icon: AppSymbol.shield, title: "Privacy Policy") {
                openURL(AppLinks.privacyPolicy)
            }
        } header: {
            Text("About")
        }
    }
}
