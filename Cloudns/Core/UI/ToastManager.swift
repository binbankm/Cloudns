import Combine
import SwiftUI

// MARK: - Apple HIG Toast Item Model

public struct ToastItem: Identifiable, Equatable {
    public let id = UUID()
    public let message: LocalizedStringKey
    public let icon: String
    public let iconColor: Color
    public let duration: TimeInterval

    public static func == (lhs: ToastItem, rhs: ToastItem) -> Bool {
        lhs.id == rhs.id
    }

    init(
        message: LocalizedStringKey,
        icon: String = AppSymbol.success,
        iconColor: Color = StatusTone.success.textColor,
        duration: TimeInterval = 2.0
    ) {
        self.message = message
        self.icon = icon
        self.iconColor = iconColor
        self.duration = duration
    }
}

// MARK: - Toast Manager (Singleton & Concurrency Safe)

@MainActor
public final class ToastManager: ObservableObject {
    public static let shared = ToastManager()

    @Published public private(set) var currentToast: ToastItem?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    // Every toast kind has one fixed symbol and color, so a toast reads the same everywhere:
    // success (green check), error (red), copied (copy symbol), information.

    /// Presents an informational toast.
    public func show(_ message: LocalizedStringKey, duration: TimeInterval = 2.0) {
        let item = ToastItem(message: message, icon: AppSymbol.info, iconColor: Color(uiColor: .secondaryLabel), duration: duration)
        present(item)
    }

    /// Presents a success toast with haptic feedback.
    public func showSuccess(_ message: LocalizedStringKey) {
        HapticManager.notification(.success)
        let item = ToastItem(message: message, icon: AppSymbol.success, iconColor: StatusTone.success.textColor, duration: 2.0)
        present(item)
    }

    /// Presents a copied-to-clipboard toast with haptic feedback.
    public func showCopied(_ message: LocalizedStringKey = "Copied to Clipboard") {
        HapticManager.impact(.light)
        let item = ToastItem(message: message, icon: AppSymbol.copy, iconColor: Color(uiColor: .secondaryLabel), duration: 1.8)
        present(item)
    }

    /// Presents an error toast with haptic feedback.
    public func showError(_ message: LocalizedStringKey) {
        HapticManager.notification(.error)
        let item = ToastItem(message: message, icon: AppSymbol.error, iconColor: StatusTone.error.textColor, duration: 2.5)
        present(item)
    }

    /// Dismisses current toast HUD
    public func dismiss() {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            self.currentToast = nil
        }
    }

    private func present(_ toast: ToastItem) {
        dismissTask?.cancel()

        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            self.currentToast = toast
        }

        dismissTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(toast.duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                if self.currentToast?.id == toast.id {
                    self.currentToast = nil
                }
            }
        }
    }
}

// MARK: - Toast Overlay Component (Apple Capsule HUD)

public struct ToastOverlay: View {
    @ObservedObject private var toastManager = ToastManager.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public var body: some View {
        Group {
            if let toast = toastManager.currentToast {
                HStack(spacing: 8) {
                    Image(systemName: toast.icon)
                        .font(IconStyle.statusFont)
                        .foregroundStyle(toast.iconColor)

                    Text(toast.message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                )
                .shadow(
                    color: Color.black.opacity(0.12),
                    radius: 16,
                    x: 0,
                    y: 6
                )
                .padding(.top, 8)
                .onTapGesture {
                    toastManager.dismiss()
                }
                .gesture(
                    DragGesture(minimumDistance: 10, coordinateSpace: .local)
                        .onEnded { value in
                            if value.translation.height < 0 {
                                toastManager.dismiss()
                            }
                        }
                )
                .zIndex(999)
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.85)),
                    removal: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9))
                ))
            }
        }
        .animation(reduceMotion ? .none : .spring(response: 0.35, dampingFraction: 0.8), value: toastManager.currentToast)
    }
}
