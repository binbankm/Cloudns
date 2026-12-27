import UIKit

// MARK: - Global Apple HIG Pure Chevron Navigation Bar

// Implements iOS 14+ native UINavigationItem.backButtonDisplayMode = .minimal
// completely eliminating mixed-language fallback text artifacts while preserving
// native swipe-to-back gestures, RTL auto-flipping, and VoiceOver accessibility.

extension UIViewController {
    private static var hasConfiguredMinimalBack = false

    public static func configureGlobalMinimalBackButton() {
        guard !hasConfiguredMinimalBack else { return }
        hasConfiguredMinimalBack = true

        let originalSelector = #selector(viewWillAppear(_:))
        let swizzledSelector = #selector(cloudns_minimalBack_viewWillAppear(_:))

        guard let originalMethod = class_getInstanceMethod(UIViewController.self, originalSelector),
              let swizzledMethod = class_getInstanceMethod(UIViewController.self, swizzledSelector) else {
            return
        }
        method_exchangeImplementations(originalMethod, swizzledMethod)

        // A second pass after the transition: pages that start in a loading
        // state (Email Routing, Scrape Shield, …) build their list only
        // once data lands, so at viewWillAppear there is no scroll view to
        // stabilise yet — those were exactly the pages still jumping.
        let didAppearSelector = #selector(viewDidAppear(_:))
        let swizzledDidAppearSelector = #selector(cloudns_minimalBack_viewDidAppear(_:))
        if let originalDidAppear = class_getInstanceMethod(UIViewController.self, didAppearSelector),
           let swizzledDidAppear = class_getInstanceMethod(UIViewController.self, swizzledDidAppearSelector) {
            method_exchangeImplementations(originalDidAppear, swizzledDidAppear)
        }
    }

    @objc private func cloudns_minimalBack_viewWillAppear(_ animated: Bool) {
        cloudns_minimalBack_viewWillAppear(animated)
        navigationItem.backButtonDisplayMode = .minimal
        stabiliseNavigationTransition()
        // Scroll views SwiftUI creates during the transition itself are not
        // in the hierarchy yet above; catch them on the next runloop.
        DispatchQueue.main.async { [weak self] in
            self?.stabiliseNavigationTransition()
        }
    }

    @objc private func cloudns_minimalBack_viewDidAppear(_ animated: Bool) {
        cloudns_minimalBack_viewDidAppear(animated)
        stabiliseNavigationTransition()
    }

    /// Keeps push/pop transitions opaque and still.
    ///
    /// SwiftUI pages built from `ScrollView`, `VStack` or conditional loading
    /// content have no opaque background of their own, so the hosting view is
    /// transparent and the previous page shows through for the whole
    /// transition (and in the safe-area strips around a loading overlay).
    /// Giving every page inside a navigation stack the grouped background
    /// makes the incoming page cover the outgoing one from the first frame;
    /// pages that paint their own background simply draw over it.
    ///
    /// Short lists also stop bouncing: with `alwaysBounceVertical` a page
    /// whose content fits the screen rubber-bands on every touch and snaps
    /// back, which reads as the list jumping. Content taller than the screen
    /// still bounces at its edges through `bounces`.
    private func stabiliseNavigationTransition() {
        guard navigationController != nil,
              !(self is UINavigationController),
              !(self is UITabBarController) else { return }
        if view.backgroundColor == nil || (view.backgroundColor?.cgColor.alpha ?? 0) < 1 {
            view.backgroundColor = DesignTokens.Colors.pageUIColor
        }
        stabiliseScrollViews(in: view)
    }

    private func stabiliseScrollViews(in root: UIView) {
        for subview in root.subviews {
            if let scrollView = subview as? UIScrollView {
                scrollView.alwaysBounceVertical = false
            }
            stabiliseScrollViews(in: subview)
        }
    }
}
