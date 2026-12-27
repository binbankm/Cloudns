import SwiftUI
#if DEBUG
import QuartzCore
#endif

@main
struct CloudnsApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        // Screenshot UI tests pass -DisableAnimations so captures never land
        // mid-transition; Debug only, Release ignores the argument.
        if ProcessInfo.processInfo.arguments.contains("-DisableAnimations") {
            UIView.setAnimationsEnabled(false)
            CATransaction.setDisableActions(true)
        }
        DemoMode.prepareIfNeeded()
        DemoMode.seedToolUsageIfNeeded()
        #endif
        AppLanguageInfo.migrateLegacyInAppLanguage()
        _ = AccountManager.shared
        NetworkPreheater.warmup()

        // iOS 26 owns the bars (Liquid Glass, floating tab bar, large-title
        // layout). Forcing the opaque UIKit appearances below on iOS 26 left
        // the five tab roots with a reserved-but-empty large-title area and
        // content showing through the floating tab bar, so the opaque pin
        // now applies only to iOS 16-25, where it removes the seam/jump it
        // was added for. Bottom clearance for the floating bar lives in
        // `DesignTokens.Spacing.tabBarClearance`.
        if #unavailable(iOS 26.0) {
            // Tab bar and bottom toolbars: the same opaque grouped background as the
            // navigation bar below, so content never shows through the bars and the
            // top and bottom edges of a page read as one surface.
            let tabBarAppearance = UITabBarAppearance()
            tabBarAppearance.configureWithOpaqueBackground()
            tabBarAppearance.backgroundColor = DesignTokens.Colors.pageUIColor
            tabBarAppearance.shadowColor = .clear
            UITabBar.appearance().standardAppearance = tabBarAppearance
            UITabBar.appearance().scrollEdgeAppearance = tabBarAppearance

            let toolbarAppearance = UIToolbarAppearance()
            toolbarAppearance.configureWithOpaqueBackground()
            toolbarAppearance.backgroundColor = DesignTokens.Colors.pageUIColor
            toolbarAppearance.shadowColor = .clear
            UIToolbar.appearance().standardAppearance = toolbarAppearance
            UIToolbar.appearance().scrollEdgeAppearance = toolbarAppearance
            UIToolbar.appearance().compactAppearance = toolbarAppearance
            UIToolbar.appearance().compactScrollEdgeAppearance = toolbarAppearance

            // MARK: - Global Apple HIG Pure Chevron Navigation Bar

            // Implements iOS 14+ minimal back button (chevron only) to eliminate
            // cross-language fallback text artifacts while preserving gestures and accessibility.
            // One opaque appearance, coloured exactly like the grouped lists
            // under it, for every bar state. The default material is near-white,
            // so on a large-title page with a pinned search field it drew a pale
            // band ending in a visible seam (plus the standard hairline) right
            // below the search field; as the bar height animated during push/pop
            // and large-title collapse, that seam swept across the top of the
            // list and the content appeared to jump and overlap the divider.
            // Matching the list background makes the height change invisible,
            // while staying opaque keeps the outgoing page from showing through
            // mid-transition. No shadow: there is no divider to overlap.
            let navBarAppearance = UINavigationBarAppearance()
            navBarAppearance.configureWithOpaqueBackground()
            navBarAppearance.backgroundColor = DesignTokens.Colors.pageUIColor
            navBarAppearance.shadowColor = .clear
            // Explicit title colours: an opaque appearance without them
            // can leave large titles the same colour as the bar.
            navBarAppearance.titleTextAttributes = [.foregroundColor: UIColor.label]
            navBarAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.label]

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

            // The same appearance at the scroll edge and once scrolled: swapping
            // between two backgrounds as content crosses the edge is itself a
            // visible jump on large-title search pages.
            UINavigationBar.appearance().standardAppearance = navBarAppearance
            UINavigationBar.appearance().compactAppearance = navBarAppearance
            UINavigationBar.appearance().scrollEdgeAppearance = navBarAppearance
            UINavigationBar.appearance().compactScrollEdgeAppearance = navBarAppearance
        }

        UIViewController.configureGlobalMinimalBackButton()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                #if DEBUG
                // Root transaction: with -DisableAnimations (screenshot runs)
                // SwiftUI state changes apply without animation too, not
                // just UIKit ones.
                .transaction { transaction in
                    if ProcessInfo.processInfo.arguments.contains("-DisableAnimations") {
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                }
                #endif
        }
        // iOS decides when this runs (see `WidgetBackgroundRefresh`); each run asks for the next one first.
        .backgroundTask(.appRefresh(WidgetBackgroundRefresh.taskIdentifier)) {
            WidgetBackgroundRefresh.schedule()
            await WidgetSnapshotRefresher.refresh(force: true)
        }
    }
}
