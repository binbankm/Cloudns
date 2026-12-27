import Combine
import SwiftUI

// MARK: - AppIconOption

public enum AppIconOption: String, CaseIterable, Identifiable {
    case primary = "AppIcon-Default"
    case cyber = "AppIcon-Cyber"
    case dark = "AppIcon-Dark"
    case gold = "AppIcon-Gold"
    case purple = "AppIcon-Purple"

    public var id: String { rawValue }

    public var iconName: String? {
        switch self {
        case .primary:
            return nil
        case .cyber:
            return "AppIcon-Cyber"
        case .dark:
            return "AppIcon-Dark"
        case .gold:
            return "AppIcon-Gold"
        case .purple:
            return "AppIcon-Purple"
        }
    }

    public var displayName: LocalizedStringKey {
        switch self {
        case .primary:
            return "Classic Orange"
        case .cyber:
            return "Cyber Cyan"
        case .dark:
            return "Stealth Dark"
        case .gold:
            return "Golden Amber"
        case .purple:
            return "Midnight Violet"
        }
    }

    public var previewImageName: String {
        return rawValue
    }
}

// MARK: - AppIconManager

@MainActor
public final class AppIconManager: ObservableObject {
    public static let shared = AppIconManager()

    @Published public private(set) var currentIcon: AppIconOption = .primary
    @Published public private(set) var isChanging: Bool = false

    /// Whether this installation can switch icons at all. The system reports false when
    /// the installed bundle declares no alternate icons, which can happen after the app
    /// is re-signed outside the App Store; the picker explains that instead of faking it.
    public var supportsAlternateIcons: Bool {
        UIApplication.shared.supportsAlternateIcons
    }

    private init() {
        self.syncCurrentIcon()
    }

    public func syncCurrentIcon() {
        guard UIApplication.shared.supportsAlternateIcons else {
            self.currentIcon = .primary
            return
        }

        let activeName = UIApplication.shared.alternateIconName
        if let activeName = activeName, let match = AppIconOption.allCases.first(where: { $0.iconName == activeName }) {
            self.currentIcon = match
        } else {
            self.currentIcon = .primary
        }
    }

    /// Switches the home-screen icon. Returns true only when the system confirms the
    /// requested icon is active afterwards, so the caller can tell the user when a
    /// change didn't take instead of showing a selection that never happened.
    @discardableResult
    public func selectIcon(_ icon: AppIconOption) async -> Bool {
        guard currentIcon != icon else { return true }
        guard !isChanging, supportsAlternateIcons else { return false }

        isChanging = true
        defer { isChanging = false }

        do {
            try await UIApplication.shared.setAlternateIconName(icon.iconName)
        } catch {
            syncCurrentIcon()
            return false
        }

        // Trust the system's record of the active icon, not the request.
        syncCurrentIcon()
        guard currentIcon == icon else { return false }
        HapticManager.success()
        return true
    }
}
