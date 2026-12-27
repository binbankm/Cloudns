import SwiftUI

// MARK: - Certificate detail rows

/// The one read-only row shape for certificate details (edge certificate cards, origin
/// certificate details): a fixed-width label column, the value right-aligned in its own
/// column, and a reserved trailing slot for the copy button, so every row's label, value
/// and copy icon line up down the card. Replaces stacked `LabeledValueRow`s inside cards,
/// whose `LabeledContent` layout reflows long values (hosts, IDs) unpredictably.
///
/// Read-only values stay secondary gray (`displayValue()`), per the menu-value color rule:
/// only a value the user can change takes the theme color. Copy icons are secondary too,
/// matching `ToolCopyValueRow`; status colors keep their fixed `StatusTone` meaning.
struct CertificateDetailRow: View {
    /// `nil` for continuation rows (the second and later hosts), which keep the label
    /// column empty so their values align with the first row's.
    let label: LocalizedStringKey?
    var copyValue: String?
    var copyToast: LocalizedStringKey = "Copied"
    let value: AnyView

    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = DesignTokens.Layout.detailLabelWidth
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        label: LocalizedStringKey?,
        copyValue: String? = nil,
        copyToast: LocalizedStringKey = "Copied",
        @ViewBuilder value: () -> some View
    ) {
        self.label = label
        self.copyValue = copyValue
        self.copyToast = copyToast
        self.value = AnyView(value())
    }

    /// Plain-text value; technical values (hosts, IDs, signatures) are monospaced.
    /// An empty value shows "Not Set" instead of a blank row.
    init(
        label: LocalizedStringKey?,
        text: String,
        isTechnical: Bool = false,
        truncatesMiddle: Bool = false,
        copyValue: String? = nil,
        copyToast: LocalizedStringKey = "Copied"
    ) {
        self.init(label: label, copyValue: copyValue, copyToast: copyToast) {
            if text.isEmpty {
                Text("Not Set")
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.tertiary)
            } else {
                Text(verbatim: text)
                    .font(isTechnical ? .subheadline.monospaced() : .subheadline)
                    .displayValue()
                    .lineLimit(truncatesMiddle ? 1 : nil)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
        }
    }

    var body: some View {
        // At accessibility sizes the fixed label column starves the value;
        // stack label above value instead of truncating both.
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                if let label {
                    Text(label)
                        .font(DesignTokens.Typography.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                    value
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                    copySlot
                }
            }
            .frame(minHeight: copyValue == nil ? DesignTokens.Spacing.none : DesignTokens.Touch.minimum)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                Text(label ?? "")
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                    .frame(width: labelWidth, alignment: .leading)
                    .accessibilityHidden(label == nil)
                value
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
                copySlot
            }
            .frame(minHeight: copyValue == nil ? DesignTokens.Spacing.none : DesignTokens.Touch.minimum)
        }
    }

    /// Fixed-width slot, present on every row so values without a copy button still end
    /// at the same right edge as copyable ones.
    @ViewBuilder
    private var copySlot: some View {
        if let copyValue, !copyValue.isEmpty {
            Button {
                copyToClipboard(copyValue, toast: copyToast)
            } label: {
                Image(systemName: AppSymbol.copy)
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label.map { Text("Copy") + Text(verbatim: " ") + Text($0) } ?? Text("Copy"))
        } else {
            Color.clear
                .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Stroke.thin)
                .accessibilityHidden(true)
        }
    }
}

/// One copyable row per host, labelled once on the first row. Hosts are never joined into
/// a comma-separated paragraph, which wraps into an unreadable block in a card.
struct CertificateHostsRows: View {
    let label: LocalizedStringKey
    let hosts: [String]

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xs) {
            if hosts.isEmpty {
                CertificateDetailRow(label: label, text: "")
            } else {
                ForEach(Array(hosts.enumerated()), id: \.offset) { index, host in
                    CertificateDetailRow(
                        label: index == 0 ? label : nil,
                        text: host,
                        isTechnical: true,
                        copyValue: host,
                        copyToast: "Host Copied"
                    )
                }
            }
        }
    }
}

// MARK: - Expiry

/// Days-left capsule for a certificate expiry, colored by urgency with the same thresholds
/// as the certificate inspector: expired or a week left is an error, a month left a warning,
/// anything longer a success. The tone's glyph rides along so the state is never color alone.
struct CertificateExpiryBadge: View {
    let expiryDate: Date

    var daysRemaining: Int {
        Int(ceil(expiryDate.timeIntervalSinceNow / 86_400))
    }

    var tone: StatusTone {
        if daysRemaining <= 7 { return .error }
        if daysRemaining <= 30 { return .warning }
        return .success
    }

    var body: some View {
        CapsuleBadge(
            text: daysRemaining >= 0 ? Text("\(daysRemaining) Days Remaining") : Text("Expired"),
            tone: .status(tone),
            systemImage: tone.symbol
        )
    }
}

/// "Expires" row: the date, with the days-left badge under it, both right-aligned in the
/// value column. An unparsable API date is shown verbatim rather than dropped.
struct CertificateExpiryRow: View {
    let expiryDate: Date?
    var rawValue: String = ""

    var body: some View {
        CertificateDetailRow(label: "Expires") {
            if let expiryDate {
                VStack(alignment: .trailing, spacing: DesignTokens.Spacing.xs) {
                    Text(verbatim: expiryDate.displayFormatted(date: .abbreviated, time: .omitted))
                        .font(DesignTokens.Typography.subheadline)
                        .displayValue()
                    CertificateExpiryBadge(expiryDate: expiryDate)
                }
            } else if !rawValue.isEmpty {
                Text(verbatim: rawValue)
                    .font(DesignTokens.Typography.subheadline.monospaced())
                    .displayValue()
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("Not Set")
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
