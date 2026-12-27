import SwiftUI

// MARK: - SettingsView

/// The Settings tab in four groups — Account, Appearance, Security & Data, About — with Log Out
/// and the version at the bottom. Rows show an outline icon, the name and the current value;
/// rows that leave the app end in the external-link arrow, rows that open a page in a chevron.
/// Drawn as unified cards (`UnifiedCardPage`) like the other tab roots.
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
            UnifiedCardPage {
                SettingsAccountSection()
                appearanceSection
                securitySection
                aboutSection
                logoutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .stableNavigationBarBackground()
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
                    if !AccountManager.shared.logoutAll() {
                        ToastManager.shared.showError("Couldn't Log Out")
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to log out of your Cloudflare account?")
            }
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        UnifiedCardSection(title: "Appearance") {
            UnifiedCardGroup {
                // Selectable values use the theme color; displayed values stay gray (MenuValueStyle).
                // The row names the choice itself, not the section it sits in ("Appearance").
                DropdownMenuRow(
                    title: "Color Scheme", icon: AppSymbol.appearance,
                    identifier: "settings-\(AppSymbol.appearance)",
                    selection: themePreference,
                    options: [
                        FeatureOption(value: "system", title: "Follow System"),
                        FeatureOption(value: "light", title: "Light"),
                        FeatureOption(value: "dark", title: "Dark")
                    ]
                ) { themePreference = $0 }
                    .unifiedCardRow()

                UnifiedCardDivider()

                NavigationLink {
                    ThemeColorPickerView()
                } label: {
                    UnifiedEntryRow(
                        "Theme Color", systemImage: AppSymbol.theme,
                        identifier: "settings-\(AppSymbol.theme)"
                    ) {
                        HStack(spacing: DesignTokens.Spacing.sm) {
                            Circle()
                                .fill(themeManager.currentColor.color)
                                .frame(width: DesignTokens.Icon.dot, height: DesignTokens.Icon.dot)
                                .accessibilityHidden(true)
                            Text(themeManager.currentColor.displayName)
                                .displayValue()
                                .lineLimit(1)
                                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                        }
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    AppIconPickerView()
                } label: {
                    UnifiedEntryRow(
                        "App Icon", systemImage: AppSymbol.appIcon,
                        identifier: "settings-\(AppSymbol.appIcon)"
                    ) {
                        Text(iconManager.currentIcon.displayName)
                            .displayValue()
                            .lineLimit(1)
                            .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                // Language follows the system per-app setting (Settings › Cloudns › Language),
                // so SwiftUI text, view-model strings, dates and widgets always agree.
                SettingsExternalRow(
                    icon: AppSymbol.language, title: "Language",
                    value: Text(AppLanguageInfo.currentDisplayName),
                    hint: "Opens the system Settings app to change the app language"
                ) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }

                UnifiedCardDivider()

                Toggle(isOn: Binding(
                    get: { hapticsEnabled },
                    set: { newValue in
                        HapticManager.selection()
                        hapticsEnabled = newValue
                    }
                )) {
                    UnifiedEntryRow(
                        "Haptic Feedback", systemImage: AppSymbol.haptics,
                        accessory: .none,
                        identifier: "settings-\(AppSymbol.haptics)"
                    )
                }
                .unifiedCardRow()
            }
        }
    }

    // MARK: - Security & data

    private var securitySection: some View {
        UnifiedCardSection(title: "Security & Data") {
            UnifiedCardGroup {
                NavigationLink {
                    AppLockSettingsView()
                } label: {
                    UnifiedEntryRow(
                        "App Lock", systemImage: authManager.biometryIcon,
                        identifier: "settings-\(authManager.biometryIcon)"
                    ) {
                        Text(isAppLockEnabled ? LocalizedStringKey("On") : LocalizedStringKey("Off"))
                            .displayValue()
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                Button {
                    HapticManager.impact(.medium)
                    showingClearCacheAlert = true
                } label: {
                    UnifiedEntryRow(
                        "Clear Local Cache", systemImage: AppSymbol.clearCache,
                        accessory: .none,
                        identifier: "settings-\(AppSymbol.clearCache)"
                    ) {
                        if cacheManager.isCalculating {
                            ProgressView()
                        } else {
                            Text(cacheManager.formattedCacheSize)
                                .displayValue()
                        }
                    }
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        UnifiedCardSection(title: "About") {
            UnifiedCardGroup {
                NavigationLink {
                    CloudflareStatusView()
                } label: {
                    UnifiedEntryRow(
                        "System Status", systemImage: AppSymbol.systemStatus,
                        identifier: "settings-\(AppSymbol.systemStatus)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                NavigationLink {
                    FeedbackView()
                } label: {
                    UnifiedEntryRow(
                        "Feedback & Diagnostics", systemImage: AppSymbol.feedback,
                        identifier: "settings-\(AppSymbol.feedback)"
                    )
                    .unifiedCardRow()
                }
                .buttonStyle(.plain)

                UnifiedCardDivider()

                SettingsCheckUpdateRow()

                UnifiedCardDivider()

                SettingsExternalRow(icon: AppSymbol.codeTags, title: "GitHub Repository") {
                    openURL(AppLinks.repository)
                }

                UnifiedCardDivider()

                SettingsExternalRow(icon: AppSymbol.shield, title: "Cloudflare Privacy Policy") {
                    openURL(AppLinks.privacyPolicy)
                }
            }
        }
    }

    // MARK: - Log out

    private var logoutSection: some View {
        UnifiedCardSection {
            UnifiedCardGroup {
                Button {
                    HapticManager.destructive()
                    showingLogoutAlert = true
                } label: {
                    // Centered destructive text, no icon: the one row that is an
                    // exit, not a destination, reads differently from the list above.
                    Text("Log Out")
                        .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.medium))
                        .foregroundStyle(StatusTone.error.textColor)
                        .lineLimit(1)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                        .frame(maxWidth: .infinity)
                        .unifiedCardRow()
                }
                .buttonStyle(.plain)
            }
        } footer: {
            SettingsVersionFooter()
        }
    }
}
