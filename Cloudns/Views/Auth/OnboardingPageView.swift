import SwiftUI

// MARK: - OnboardingPageView

/// One onboarding page: the preview card on a theme-tinted panel, then tag, title and description.
struct OnboardingPageView: View {
    let page: OnboardingPage

    var body: some View {
        VStack(spacing: 0) {
            OnboardingPreviewPanel(preview: page.preview)
                .padding(.horizontal, 20)
                .padding(.top, 12)

            Spacer(minLength: 24)

            CapsuleBadge(page.badge, tone: .accent)
                .padding(.bottom, 10)

            Text(page.title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 24)
                .padding(.bottom, 8)

            // No line limit: at large text sizes three lines would cut the sentence off,
            // and the spacers above and below absorb the extra height.
            Text(page.description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)

            Spacer(minLength: 16)
        }
        // Cap the column on iPad like the login form; on iPhone this changes nothing.
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Preview panel

/// The theme-tinted panel holding a sample card, so each page shows what the app can do.
private struct OnboardingPreviewPanel: View {
    let preview: OnboardingPreview
    @Environment(\.themeAccent) private var accent

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(preview.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let count = preview.count {
                    CapsuleBadge(verbatim: count, tone: .accent)
                }
            }
            .padding(.horizontal, LayoutSpacing.cardPadding)
            .padding(.vertical, 12)

            ForEach(Array(preview.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    CardRowDivider()
                }
                OnboardingPreviewRowView(row: row)
            }
        }
        .padding(.bottom, 6)
        .adaptiveCardSurface()
        .padding(18)
        .background(accent.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: CardStyle.cornerRadius + 8, style: .continuous))
        // Sample data, not the user's account: keep it out of VoiceOver so the page
        // reads as tag, title and description only.
        .accessibilityHidden(true)
    }
}

private struct OnboardingPreviewRowView: View {
    let row: OnboardingPreviewRow
    @Environment(\.themeAccent) private var accent

    var body: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                row.title
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if let detail = row.detail {
                    detail
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, LayoutSpacing.cardPadding)
        .frame(minHeight: LayoutSpacing.minTapTarget)
    }

    @ViewBuilder
    private var leading: some View {
        // One leading column width on every page, so row titles do not jump sideways
        // when swiping from the DNS preview (type badges) to the icon previews.
        Group {
            switch row.leading {
            case let .recordType(type):
                CapsuleBadge(verbatim: type, tone: .accent)
            case let .icon(symbol):
                ListRowIcon(icon: symbol)
            }
        }
        .frame(width: 44)
    }

    @ViewBuilder
    private var trailing: some View {
        switch row.trailing {
        case let .proxied(isOn):
            Image(systemName: AppSymbol.cloud)
                .font(.footnote)
                .foregroundStyle(isOn ? accent : Color(uiColor: .tertiaryLabel))
                .accessibilityLabel(isOn ? Text("Proxied") : Text("DNS Only"))
        case let .value(text):
            text
                .font(.subheadline)
                .displayValue()
        case .chevron:
            RowChevron()
        }
    }
}
