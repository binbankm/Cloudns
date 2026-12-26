import SwiftUI

@main
struct CloudnsApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        DemoMode.prepareIfNeeded()
        DemoMode.seedToolUsageIfNeeded()
        #endif
        AppLanguageInfo.migrateLegacyInAppLanguage()
        _ = AccountManager.shared
        NetworkPreheater.warmup()

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        // MARK: - Global Apple HIG Pure Chevron Navigation Bar

        // Implements iOS 14+ minimal back button (chevron only) to eliminate
        // cross-language fallback text artifacts while preserving gestures and accessibility.
        let navBarAppearance = UINavigationBarAppearance()
        navBarAppearance.configureWithDefaultBackground()

        let backButtonAppearance = UIBarButtonItemAppearance()
        backButtonAppearance.normal.titleTextAttributes = [
            .foregroundColor: UIColor.clear,
            .font: UIFont.systemFont(ofSize: 0.1)
        ]
        backButtonAppearance.highlighted.titleTextAttributes = [
            .foregroundColor: UIColor.clear,
            .font: UIFont.systemFont(ofSize: 0.1)
        ]
        navBarAppearance.backButtonAppearance = backButtonAppearance

        UINavigationBar.appearance().standardAppearance = navBarAppearance
        UINavigationBar.appearance().compactAppearance = navBarAppearance

        // At the scroll edge (content not scrolled under the bar) the bar must stay transparent
        // with no hairline, as in the system default. Reusing the default-background appearance
        // here made every large-title screen show an opaque band with a separator line on top of
        // the list (Settings, DNS records). The material background now appears only after scrolling.
        let scrollEdgeAppearance = UINavigationBarAppearance()
        scrollEdgeAppearance.configureWithTransparentBackground()
        scrollEdgeAppearance.backButtonAppearance = backButtonAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = scrollEdgeAppearance
        UINavigationBar.appearance().compactScrollEdgeAppearance = scrollEdgeAppearance

        UIViewController.configureGlobalMinimalBackButton()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        // iOS decides when this runs (see `WidgetBackgroundRefresh`); each run asks for the next one first.
        .backgroundTask(.appRefresh(WidgetBackgroundRefresh.taskIdentifier)) {
            WidgetBackgroundRefresh.schedule()
            await WidgetSnapshotRefresher.refresh(force: true)
        }
    }
}
