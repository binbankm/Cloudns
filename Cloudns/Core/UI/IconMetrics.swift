import SwiftUI

// MARK: - Icon specs

/// Every icon size in the app, in one place. A screen uses one spec per kind of icon, so sizes, weights
/// and the column the row text starts in stay the same from page to page.
///
/// - `listRow`: the leading icon of a list or navigation entry (outline, theme color, fixed 28 pt column).
/// - `inline`: an icon inside a compact card or metric tile.
/// - `tile`: the icon on a shortcut tile (dashboard tool deck).
/// - `header`: the large icon at the top of a feature page.
/// - `hero`: onboarding illustrations.
enum IconSpec: CaseIterable, Sendable {
    case listRow
    case inline
    case tile
    case header
    case hero

    /// Glyph point size before Dynamic Type scaling.
    var pointSize: CGFloat {
        switch self {
        case .listRow: return 19
        case .inline: return 15
        case .tile: return 22
        case .header: return 40
        case .hero: return 64
        }
    }

    /// Width of the column the glyph is centred in, so row text lines up whatever the glyph's shape.
    var columnWidth: CGFloat {
        switch self {
        case .listRow: return 28
        case .inline: return 20
        case .tile: return 30
        case .header: return 56
        case .hero: return 88
        }
    }

    var weight: Font.Weight {
        switch self {
        case .listRow, .inline, .tile: return .regular
        case .header, .hero: return .light
        }
    }

    /// Dynamic Type text style the glyph scales with.
    var textStyle: Font.TextStyle {
        switch self {
        case .listRow, .tile: return .body
        case .inline: return .footnote
        case .header, .hero: return .largeTitle
        }
    }
}

/// Specs for icons that are not list entries.
enum IconStyle {
    /// Empty-state and error-state illustration.
    static let emptyStateFont: Font = .system(size: 44, weight: .light)
    /// Glyph inside a badge or chip.
    static let badgeFont: Font = .caption2.weight(.semibold)
    /// Status glyph next to a line of text (toasts, inline results).
    static let statusFont: Font = .subheadline.weight(.semibold)
}
