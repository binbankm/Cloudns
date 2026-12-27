import SwiftUI

/// The single source of truth for every visual design value in the app and
/// its widgets. This file lives in `Shared/` and is compiled into the app,
/// the widget extension and the widget snapshot tests, so all three draw
/// with the same values. Views must use these tokens instead of hard-coded
/// numbers; `DesignTokenTests` enforces it across both source trees.
///
/// Semantic system colors (`.primary`, `.secondary`) and the theme accent
/// are tokens by definition: they adapt to light/dark mode and the user's
/// theme, so they are written directly rather than wrapped. Page and card
/// backgrounds go through `Colors` so every page shares one pair. Fixed
/// status colors live in `StatusTone`.
enum DesignTokens {
    // MARK: Colors

    /// The one page/card background pair for the whole app. The system grouped
    /// background is pure black in dark mode, which made short pages read as a
    /// grey card floating on black with an empty black lower half; the page
    /// colour is lifted slightly in dark mode so page and card sit closer,
    /// while light mode keeps the system grouped values. Navigation bar, tab
    /// bar and toolbar paint `page` too, so no seam appears between them.
    enum Colors {
        static let pageUIColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0.07, alpha: 1)
                : .systemGroupedBackground
        }

        static var page: Color { Color(uiColor: pageUIColor) }

        static var card: Color { Color(uiColor: .secondarySystemGroupedBackground) }
    }

    // MARK: Corner radius

    enum Radius {
        static let small: CGFloat = 6
        static let inner: CGFloat = 12
        static let card: CGFloat = 18
    }

    // MARK: Spacing

    enum Spacing {
        // Scale
        static let none: CGFloat = 0
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
        static let xl: CGFloat = 16
        static let xxl: CGFloat = 20
        static let section: CGFloat = 24
        static let xxxl: CGFloat = 32

        // Semantic aliases (same scale, named by role)
        /// Side margin of card pages (matches the card grid).
        static let page: CGFloat = xl
        /// Inner padding of a card.
        static let cardPadding: CGFloat = xl
        /// Gap between cards in a grid.
        static let grid: CGFloat = lg
        /// Gap between an icon and the text next to it.
        static let iconText: CGFloat = lg
        /// Gap between a card's lines of text.
        static let textStack: CGFloat = xs
        /// Gap between a section header and its first card.
        static let headerToContent: CGFloat = md
        /// Extra bottom room so the last card clears the tab bar. The iOS 26
        /// floating tab bar sits higher and lets content scroll under it, so
        /// 32 pt left the last card half-hidden behind the glass; 96 pt
        /// (bar + its bottom margin + breathing room) clears it on every OS.
        static let tabBarClearance: CGFloat = 96
    }

    // MARK: Typography

    enum Typography {
        static let title: Font = .title
        static let title2: Font = .title2
        static let title3: Font = .title3
        static let headline: Font = .headline
        static let body: Font = .body
        static let callout: Font = .callout
        static let subheadline: Font = .subheadline
        static let footnote: Font = .footnote
        static let caption: Font = .caption
        static let caption2: Font = .caption2

        /// Glyph size for empty/error-state illustrations.
        static let emptyStateSize: CGFloat = 44
        /// Empty-state and error-state illustration font.
        static let emptyStateFont: Font = .system(size: emptyStateSize, weight: Weight.light)
        /// Status glyph next to a line of text (toasts, inline results).
        static let statusFont: Font = subheadline.weight(Weight.semibold)
        /// Capsule badge text.
        static let badgeFont: Font = caption2.weight(Weight.semibold)
        /// Rounded stat-tile number.
        static let statNumber: Font = .system(.title2, design: .rounded).weight(Weight.bold)
        static let footnoteRounded: Font = .system(.footnote, design: .rounded)
        static let caption2Rounded: Font = .system(.caption2, design: .rounded)
        static let title3Rounded: Font = .system(.title3, design: .rounded)

        /// Extra leading for multi-line body copy.
        static let lineSpacing: CGFloat = 2
        /// Extra leading for dense multi-line copy.
        static let lineSpacingTight: CGFloat = 1
        /// Letter spacing for uppercase eyebrow labels.
        static let trackingEyebrow: CGFloat = 0.4
        /// How far a single-line label may shrink before truncating.
        static let minimumScale: CGFloat = 0.8
        /// Shrink floor for labels that must stay whole (badges, values).
        static let minimumScaleTight: CGFloat = 0.7
    }

    // MARK: Font weight

    enum Weight {
        static let light: Font.Weight = .light
        static let regular: Font.Weight = .regular
        static let medium: Font.Weight = .medium
        static let semibold: Font.Weight = .semibold
        static let bold: Font.Weight = .bold
        static let heavy: Font.Weight = .heavy
    }

    // MARK: Stroke

    enum Stroke {
        static let hairline: CGFloat = 0.5
        static let thin: CGFloat = 1
        static let medium: CGFloat = 1.5
        static let thick: CGFloat = 2
        static let chart: CGFloat = 2.5
    }

    // MARK: Shadow

    enum Shadow {
        static let smallRadius: CGFloat = 4
        static let cardRadius: CGFloat = 8
        static let yOffset: CGFloat = 2
        static let yOffsetSmall: CGFloat = 1
        static let yOffsetRaised: CGFloat = 3
        static let yOffsetFloating: CGFloat = 6
    }

    // MARK: Touch

    enum Touch {
        /// Minimum tappable size (Apple HIG: 44 × 44 pt).
        static let minimum: CGFloat = 44
    }

    // MARK: Layout

    enum Layout {
        /// Widest a card page's column gets on iPad, so lines stay readable.
        static let readableWidth: CGFloat = 960
        /// Column cap for the login / onboarding forms on iPad.
        static let authColumnWidth: CGFloat = 560
        /// Compact cluster cap for the icon / theme pickers on iPad.
        static let pickerClusterWidth: CGFloat = 440
        /// Widest a segmented control gets before it looks stretched.
        static let segmentedMaxWidth: CGFloat = 320
        /// Minimum height of a unified entry row (icon + title + subtitle).
        static let entryRowMinHeight: CGFloat = 56
        /// Minimum height of a toolbox grid card.
        static let toolCardMinHeight: CGFloat = 108
        /// Minimum height of a stat tile.
        static let statTileMinHeight: CGFloat = 96
        /// Minimum height of a primary action button, padding included.
        static let actionButtonMinHeight: CGFloat = 44
        /// Label height inside a bordered-prominent button: the style adds
        /// its own vertical padding, so a 44 pt label made a ~64 pt button.
        static let actionButtonLabelMinHeight: CGFloat = 28
        /// Minimum height of a chart inspection readout.
        static let chartReadoutMinHeight: CGFloat = 48
        /// Reserved height for a two-line caption under a shortcut tile.
        static let captionTwoLineMinHeight: CGFloat = 36
        /// Reserved height for a two-line tool name.
        static let toolNameTwoLineMinHeight: CGFloat = 28
        /// Capsule badge horizontal padding.
        static let badgeHorizontalPadding: CGFloat = Spacing.md
        /// Capsule badge vertical padding.
        static let badgeVerticalPadding: CGFloat = Spacing.xs

        // Charts and panes: one height per role, everywhere.
        /// Dashboard traffic chart (compact, inside the overview card).
        static let chartHeightCompact: CGFloat = 160
        /// Every analytics chart.
        static let chartHeight: CGFloat = 220
        /// Traffic map pane.
        static let mapHeight: CGFloat = 260
        /// Scrollable log console pane.
        static let logPaneHeight: CGFloat = 280
        /// Full-page analytics loading / empty state.
        static let analyticsStateMinHeight: CGFloat = 450

        // Multi-line editors: three tiers by content, no per-page heights.
        /// Expression / URL editors.
        static let editorMinHeightCompact: CGFloat = 60
        /// PEM, feedback, JSON and console editors.
        static let editorMinHeight: CGFloat = 120
        /// Code editors.
        static let editorMinHeightLarge: CGFloat = 180

        // Columns: labels and values line up across pages.
        /// Trailing numeric value column in analytics rows.
        static let valueColumnWidth: CGFloat = 52
        /// Weight value column in load-balancer pool rows.
        static let weightColumnWidth: CGFloat = 36
        /// Row-index column in data tables.
        static let tableIndexColumnWidth: CGFloat = 50
        /// Minimum width of a segmented control in a table toolbar.
        static let tableSegmentedMinWidth: CGFloat = 90
        /// Data-table column width (scaled with Dynamic Type).
        static let tableColumnWidth: CGFloat = 140
        /// Data-table column label width (scaled with Dynamic Type).
        static let tableColumnLabelWidth: CGFloat = 110
        /// Certificate detail label column (scaled with Dynamic Type).
        static let detailLabelWidth: CGFloat = 88
        /// DNS record type badge column (scaled with Dynamic Type).
        static let dnsTypeColumnWidth: CGFloat = 72
        /// Cap for the DNS type badge column at large Dynamic Type sizes.
        static let dnsTypeColumnMaxWidth: CGFloat = 96
        /// Numeric field width range in settings rows.
        static let numericFieldMinWidth: CGFloat = 80
        static let numericFieldMaxWidth: CGFloat = 140

        // Dots, indicators and picker rings.
        /// Legend dot next to a chart series name.
        static let legendDot: CGFloat = 6
        /// Halo behind a legend dot.
        static let legendHalo: CGFloat = 16
        /// Inner dot of the zone status ring.
        static let statusDotInner: CGFloat = 3.5
        /// Page indicator: current page capsule and idle dot.
        static let pageIndicatorCurrentWidth: CGFloat = 24
        static let pageIndicatorDot: CGFloat = 7
        /// Selection check badge on picker cells.
        static let checkBadge: CGFloat = 24
        /// Icon / theme picker selection ring diameter.
        static let pickerRingDiameter: CGFloat = 56
        /// How far the picker artwork sits inside its ring.
        static let pickerRingInset: CGFloat = 10
        /// Feature-page header icon disc, and its Dynamic Type cap.
        static let headerIconDiameter: CGFloat = 50
        static let headerIconDiameterMax: CGFloat = 64
        /// Default glyph disc for standalone row icons.
        static let iconDisc: CGFloat = 34
        /// Map marker base size.
        static let mapMarker: CGFloat = 12
        /// Widget identity (account / zone) column width.
        static let widgetIdentityWidth: CGFloat = 122
        /// Optical shrink for wide glyphs (hare, hand, gearshape.2) so they
        /// match the visual weight of tall glyphs in the same icon column.
        static let iconOpticalScaleWide: CGFloat = 0.82
        /// Widget quick-action icon row height.
        static let widgetActionRowHeight: CGFloat = 26
        /// Widget leading icon column width.
        static let widgetIconColumn: CGFloat = 14
    }

    // MARK: Icon

    enum Icon {
        static let dot: CGFloat = 8
        static let inline: CGFloat = 16
        static let listRow: CGFloat = 19
        static let tile: CGFloat = 22
        static let header: CGFloat = 40
        static let hero: CGFloat = 64

        static let inlineColumn: CGFloat = 20
        static let column: CGFloat = 28
        static let tileColumn: CGFloat = 30
        static let headerColumn: CGFloat = 56
        static let heroColumn: CGFloat = 88

        /// One spec per kind of icon, so glyph size, weight and the column
        /// row text starts in stay the same from page to page.
        ///
        /// - `listRow`: leading icon of a list/navigation entry.
        /// - `inline`: icon inside a compact card or metric tile.
        /// - `tile`: icon on a shortcut tile (dashboard/toolbox).
        /// - `header`: large icon at the top of a feature page.
        /// - `hero`: onboarding illustrations.
        enum Spec: CaseIterable, Sendable {
            case listRow
            case inline
            case tile
            case header
            case hero

            var pointSize: CGFloat {
                switch self {
                case .listRow: return Icon.listRow
                case .inline: return Icon.inline
                case .tile: return Icon.tile
                case .header: return Icon.header
                case .hero: return Icon.hero
                }
            }

            var columnWidth: CGFloat {
                switch self {
                case .listRow: return Icon.column
                case .inline: return Icon.inlineColumn
                case .tile: return Icon.tileColumn
                case .header: return Icon.headerColumn
                case .hero: return Icon.heroColumn
                }
            }

            var weight: Font.Weight {
                switch self {
                case .listRow, .inline, .tile: return Weight.medium
                case .header: return Weight.regular
                case .hero: return Weight.light
                }
            }

            var textStyle: Font.TextStyle {
                switch self {
                case .listRow, .tile: return .body
                case .inline: return .footnote
                case .header, .hero: return .largeTitle
                }
            }
        }
    }

    // MARK: Opacity

    enum Opacity {
        static let hidden: Double = 0
        static let hairlineLight: Double = 0.05
        static let hairlineDark: Double = 0.09
        static let shadowLight: Double = 0.05
        static let shadowDark: Double = 0.22
        static let faint: Double = 0.08
        static let subtle: Double = 0.12
        static let muted: Double = 0.2
        static let medium: Double = 0.32
        static let disabled: Double = 0.4
        static let secondary: Double = 0.6
        static let prominent: Double = 0.75
        static let nearOpaque: Double = 0.85
        static let opaque: Double = 1
    }

    // MARK: Material

    enum Material {
        /// Full-screen shield / lock overlay.
        static let overlay: SwiftUI.Material = .regularMaterial
        /// Floating toast background.
        static let toast: SwiftUI.Material = .ultraThinMaterial
    }

    // MARK: Animation

    enum Motion {
        static let durationFast: Double = 0.15
        static let durationStandard: Double = 0.25
        /// How long a toast stays on screen.
        static let toastDuration: Double = 2.5
        /// Period of the repeating map pulse animation.
        static let pulseDuration: Double = 2

        static let fast: Animation = .easeInOut(duration: durationFast)
        static let standard: Animation = .easeInOut(duration: durationStandard)
        static let easeOutFast: Animation = .easeOut(duration: durationFast)
        static let easeOutStandard: Animation = .easeOut(duration: durationStandard)
        /// Standard spring for sheets, toasts and selection changes.
        static let spring: Animation = .spring(response: 0.35, dampingFraction: 0.8)
        /// Spring with a little more bounce (badges, pickers).
        static let springBouncy: Animation = .spring(response: 0.32, dampingFraction: 0.72)
    }
}
