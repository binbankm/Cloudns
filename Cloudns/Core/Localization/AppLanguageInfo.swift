import Foundation

/// App language helpers. The language is chosen in the system per-app setting
/// (Settings › Cloudns › Language), which iOS offers because `CFBundleLocalizations` lists the languages.
enum AppLanguageInfo {
    /// Name of the language the app is currently running in, written in that language (e.g. "简体中文").
    static var currentDisplayName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        let locale = Locale(identifier: code)
        return locale.localizedString(forIdentifier: code)?.localizedCapitalized ?? code
    }

    /// One-time migration from the old in-app language picker: a non-system choice is handed to the
    /// system per-app language (`AppleLanguages` in the app's own defaults, which is what the Settings
    /// app writes), then the old key is removed.
    static func migrateLegacyInAppLanguage(defaults: UserDefaults = .standard) {
        guard let legacy = defaults.string(forKey: AppStorageKey.appLanguage) else { return }
        if legacy != "system", !legacy.isEmpty {
            defaults.set([legacy], forKey: "AppleLanguages")
        }
        defaults.removeObject(forKey: AppStorageKey.appLanguage)
    }
}
