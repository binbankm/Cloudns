import SwiftUI

// MARK: - OnboardingPageView

/// One onboarding page: the preview card on a theme-tinted panel, then tag, title and description.
struct OnboardingPageView: View {
    let page: OnboardingPage

    var body: some View {
        // Scrolls instead of clipping at small heights (landscape, large text);
        // the content still fills the page when it fits, so spacers keep working.
        GeometryReader { geo in
            ScrollView {
                pageContent
                    .frame(minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var pageContent: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            OnboardingPreviewPanel(preview: page.preview)
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.top, DesignTokens.Spacing.lg)

            Spacer(minLength: DesignTokens.Spacing.section)

            CapsuleBadge(page.badge, tone: .accent)
                .padding(.bottom, DesignTokens.Spacing.lg)

            Text(page.title)
                .font(DesignTokens.Typography.title2.weight(DesignTokens.Weight.bold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                .padding(.horizontal, DesignTokens.Spacing.section)
                .padding(.bottom, DesignTokens.Spacing.md)

            // No line limit: at large text sizes three lines would cut the sentence off,
            // and the spacers above and below absorb the extra height.
            Text(page.description)
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)

            Spacer(minLength: DesignTokens.Spacing.page)
        }
        // Cap the column on iPad like the login form; on iPhone this changes nothing.
        .frame(maxWidth: DesignTokens.Layout.authColumnWidth)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Preview panel

/// The theme-tinted panel holding a sample card, so each page shows what the app can do.
private struct OnboardingPreviewPanel: View {
    let preview: OnboardingPreview
    @Environment(\.themeAccent) private var accent

    var body: some View {
        UnifiedCardGroup {
            HStack {
                Text(preview.title)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                Spacer()
                if let count = preview.count {
                    CapsuleBadge(verbatim: count, tone: .accent)
                }
            }
            .unifiedCardRow()

            ForEach(Array(preview.rows.enumerated()), id: \.offset) { _, row in
                UnifiedCardDivider()
                OnboardingPreviewRowView(row: row)
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .background(accent.opacity(DesignTokens.Opacity.subtle))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        // Sample data, not the user's account: keep it out of VoiceOver so the page
        // reads as tag, title and description only.
        .accessibilityHidden(true)
    }
}

private struct OnboardingPreviewRowView: View {
    let row: OnboardingPreviewRow
    @Environment(\.themeAccent) private var accent

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            leading
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                row.title
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                // The detail line is always drawn (blank when a row has none) so
                // every preview row — and therefore every page's panel — is the
                // same height and the title does not jump while swiping.
                (row.detail ?? Text(verbatim: " "))
                    .font(DesignTokens.Typography.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(DesignTokens.Typography.minimumScale)
            }
            Spacer(minLength: DesignTokens.Spacing.md)
            trailing
        }
        .unifiedCardRow()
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
        .frame(width: DesignTokens.Touch.minimum)
    }

    @ViewBuilder
    private var trailing: some View {
        switch row.trailing {
        case let .proxied(isOn):
            Image(systemName: AppSymbol.cloud)
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(isOn ? accent : Color(uiColor: .tertiaryLabel))
                .accessibilityLabel(isOn ? Text("Proxied") : Text("DNS Only"))
        case let .value(text):
            text
                .font(DesignTokens.Typography.subheadline)
                .displayValue()
        case .chevron:
            RowChevron()
        }
    }
}
