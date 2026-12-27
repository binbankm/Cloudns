import SwiftUI

// MARK: - Contrast-aware secondary text

/// Low-emphasis text that follows the system "Increase Contrast" setting: the quieter style normally,
/// plain `.secondary` (secondaryLabel, which iOS also strengthens) when contrast is increased.
private struct ContrastAwareSecondaryModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let level: Level

    enum Level {
        /// `.tertiary`
        case tertiary
        /// `.secondary` at a reduced opacity.
        case dimmed(Double)
    }

    func body(content: Content) -> some View {
        if contrast == .increased {
            content.foregroundStyle(.secondary)
        } else {
            switch level {
            case .tertiary: content.foregroundStyle(.tertiary)
            case .dimmed(let opacity): content.foregroundStyle(.secondary.opacity(opacity))
            }
        }
    }
}

extension View {
    /// Tertiary text/glyph that becomes `.secondary` under "Increase Contrast".
    func subtleForeground() -> some View {
        modifier(ContrastAwareSecondaryModifier(level: .tertiary))
    }

    /// `.secondary` at `opacity`, full `.secondary` under "Increase Contrast".
    func dimmedSecondaryForeground(_ opacity: Double) -> some View {
        modifier(ContrastAwareSecondaryModifier(level: .dimmed(opacity)))
    }
}
