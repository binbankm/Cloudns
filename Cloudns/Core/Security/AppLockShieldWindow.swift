import SwiftUI
import UIKit

// MARK: - AppLockShieldController

/// Presents the App Lock shield in a dedicated `UIWindow` above every other window.
///
/// SwiftUI `.overlay` modifiers only cover the view they are attached to, so sheets and
/// full-screen covers (e.g. those opened by deep links or widgets) would be drawn on top of
/// an overlay-based lock screen. A separate window at `.alert + 1` covers all of them.
@MainActor
final class AppLockShieldController {
    static let shared = AppLockShieldController()

    private var shieldWindow: UIWindow?

    private init() {}

    var isVisible: Bool { shieldWindow != nil }

    func setVisible(_ visible: Bool) {
        if visible {
            show()
        } else {
            hide()
        }
    }

    private func show() {
        guard shieldWindow == nil else { return }
        guard let scene = Self.activeWindowScene() else { return }

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        let host = UIHostingController(rootView: AppLockShieldView())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.backgroundColor = .clear
        window.isHidden = false
        shieldWindow = window
    }

    private func hide() {
        guard let window = shieldWindow else { return }
        window.isHidden = true
        window.rootViewController = nil
        shieldWindow = nil
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }
}

// MARK: - AppLockShieldView

/// Full-screen privacy shield shown while the app is locked or not in the foreground.
struct AppLockShieldView: View {
    @ObservedObject private var authManager = AppAuthManager.shared

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.regularMaterial)
                .ignoresSafeArea()

            Image(systemName: AppSymbol.appLock)
                .font(IconStyle.emptyStateFont)
                .dimmedSecondaryForeground(0.6)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if !authManager.isUnlocked {
                HapticManager.impact(.light)
                authManager.authenticate()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Cloudns is locked"))
        .accessibilityAddTraits(.isButton)
    }
}
