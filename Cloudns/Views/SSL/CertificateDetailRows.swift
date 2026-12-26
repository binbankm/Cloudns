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

    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 88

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
                    .font(.subheadline)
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
        HStack(alignment: .center, spacing: LayoutSpacing.iconText) {
            Text(label ?? "")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(label == nil)
            value
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
            copySlot
        }
        .frame(minHeight: 32)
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
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Copy"))
        } else {
            Color.clear
                .frame(width: 28, height: 1)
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
        VStack(spacing: 4) {
            if hosts.isEmpty {
                CertificateDetailRow(label: label, text: "")
            } else {
                ForEach(Array(hosts.enumerated()), id: \.offset) { index, host in
                    CertificateDetailRow(
                        label: index == 0 ? label : nil,
                        text: host,
                        isTechnical: true,
                        truncatesMiddle: true,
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
                VStack(alignment: .trailing, spacing: 4) {
                    Text(verbatim: expiryDate.displayFormatted(date: .abbreviated, time: .omitted))
                        .font(.subheadline)
                        .displayValue()
                    CertificateExpiryBadge(expiryDate: expiryDate)
                }
            } else if !rawValue.isEmpty {
                Text(verbatim: rawValue)
                    .font(.subheadline.monospaced())
                    .displayValue()
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text("Not Set")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
