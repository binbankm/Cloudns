import SwiftUI

// MARK: - Widget layout

extension View {
    /// The space between a Home Screen widget's edge and its content. From iOS 17 the system adds its
    /// own content margins around every widget, so padding on top of them would squeeze the content
    /// twice (and truncate it); only iOS 16 needs the padding from the view itself.
    @ViewBuilder
    func widgetContentPadding(_ legacyPadding: CGFloat = 12) -> some View {
        if #available(iOS 17.0, *) {
            self
        } else {
            self.padding(legacyPadding)
        }
    }

    /// Widgets have a fixed size, so text stops growing at Extra Large; beyond that every label would
    /// truncate. The app itself still follows the full Dynamic Type range.
    func widgetTextSizeLimit() -> some View {
        dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - Strings

private final class WidgetResourcesToken {}

extension Bundle {
    /// The bundle holding the widget string catalog: the extension itself on device, the test bundle in
    /// the snapshot tests (which is what lets the snapshots render every language).
    static var widgetResources: Bundle {
        Bundle(for: WidgetResourcesToken.self)
    }
}

// MARK: - Metric row

/// One metric line: icon, title, value. The value keeps its full width; the title shrinks first and
/// only then truncates, so numbers are never cut off. Stacked rows split the available height evenly.
struct WidgetMetricRow: View {
    let title: LocalizedStringKey
    let value: Text
    let icon: String
    /// A colour with meaning (errors in red); `nil` uses the theme colour.
    let tint: Color?
    /// For free text such as a branch name: the title stays readable and the value is shortened in
    /// the middle instead (numbers keep priority over their title).
    var valueIsName = false

    /// A number or name shown as is.
    init(title: LocalizedStringKey, value: String, icon: String, tint: Color? = nil, valueIsName: Bool = false) {
        self.init(title: title, value: Text(verbatim: value), icon: icon, tint: tint)
        self.valueIsName = valueIsName
    }

    /// A value that is itself a word to translate (a status).
    init(title: LocalizedStringKey, localizedValue: LocalizedStringKey, icon: String, tint: Color? = nil) {
        self.init(title: title, value: Text(localizedValue, bundle: .widgetResources), icon: icon, tint: tint)
    }

    init(title: LocalizedStringKey, value: Text, icon: String, tint: Color? = nil) {
        self.title = title
        self.value = value
        self.icon = icon
        self.tint = tint
    }

    @Environment(\.widgetAccent) private var accent

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint ?? accent)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(title, bundle: .widgetResources)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(valueIsName ? 2 : 0)
            Spacer(minLength: 4)
            value
                .font(.system(.footnote, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(valueIsName ? 0.85 : 0.7)
                .truncationMode(valueIsName ? .middle : .tail)
                .layoutPriority(1)
        }
        // Rows share the height left under the header, so a widget has no empty band in the middle.
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Badge

/// A small capsule label (status, proxy, branch). It never wraps onto two lines.
struct WidgetBadge: View {
    let title: Text
    var icon: String?
    /// A colour with meaning; `nil` uses the theme colour.
    var tint: Color?

    @Environment(\.widgetAccent) private var accent

    var body: some View {
        HStack(spacing: 3) {
            if let icon {
                Image(systemName: icon)
                    .accessibilityHidden(true)
            }
            title
                .lineLimit(1)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(tint ?? accent)
        .fixedSize()
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background((tint ?? accent).opacity(0.12), in: Capsule())
    }
}

/// A status dot with its label, followed by a badge when there is room for both.
struct WidgetStatusLine: View {
    let status: Text
    let dotColor: Color
    var badge: WidgetBadge?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                statusLabel
                badge
            }
            statusLabel
        }
    }

    private var statusLabel: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            status
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .fixedSize()
    }
}

// MARK: - Medium layout

enum WidgetMediumLayout {
    /// Width of a medium widget's left (name/status) column. The metrics column gets the rest, so
    /// its labels have room in every language: about 165 pt on a 6.1" iPhone, 150 pt on the smallest.
    static let identityWidth: CGFloat = 122
}

// MARK: - Header

/// Icon + name (+ optional status dot or count) at the top of a small widget. The icon follows
/// the theme colour unless `iconColor` carries a status meaning (attention warning).
struct WidgetSmallHeader: View {
    let icon: String
    let name: String
    var dotColor: Color?
    var iconColor: Color?
    var trailingText: String?

    @Environment(\.widgetAccent) private var accent

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(iconColor ?? accent)
                .accessibilityHidden(true)
            Text(verbatim: name)
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if let trailingText {
                Text(verbatim: trailingText)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }
        }
    }
}

/// Icon + name + optional subtitle at the top of a medium widget's left column.
struct WidgetMediumHeader: View {
    let icon: String
    let name: String
    /// Omitted when the value is not known, rather than showing a placeholder.
    let subtitle: Text?

    @Environment(\.widgetAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: icon)
                    .font(.body.weight(.bold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                // Always one line: a two-line name broke "example.com" and "api-gateway" at the dot or
                // hyphen. Long names shrink first, then lose their middle so both ends stay readable.
                Text(verbatim: name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .allowsTightening(true)
                    .truncationMode(.middle)
            }
            if let subtitle {
                subtitle
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }
}

// MARK: - Number formatting

/// Compact numbers for the small widget space: 987, 12.3K, 4.6M, 1.2B; byte sizes up to TB.
enum WidgetNumberFormat {
    static func compact(_ value: Int) -> String {
        let magnitude = abs(Double(value))
        switch magnitude {
        case 1_000_000_000...: return trimmed(Double(value) / 1_000_000_000) + "B"
        case 1_000_000...: return trimmed(Double(value) / 1_000_000) + "M"
        case 1_000...: return trimmed(Double(value) / 1_000) + "K"
        default: return "\(value)"
        }
    }

    static func bytes(_ value: Int) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var size = Double(max(0, value))
        var index = 0
        while size >= 1_024, index < units.count - 1 {
            size /= 1_024
            index += 1
        }
        return index == 0 ? "\(Int(size)) B" : "\(trimmed(size)) \(units[index])"
    }

    /// One decimal below 100 (12.3), none from 100 (123), so the text stays short.
    private static func trimmed(_ value: Double) -> String {
        abs(value) >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
    }
}
