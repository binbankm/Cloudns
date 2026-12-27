import SwiftUI

// MARK: - Error message text

/// Shows error text through `CloudflareErrorPresenter`: the localized summary, and Cloudflare's original
/// message folded under "Details" when the summary replaced it.
struct ErrorMessageText: View {
    let presented: PresentedError
    var font: Font = .subheadline
    var alignment: HorizontalAlignment = .center

    @State private var showsDetail = false

    init(_ raw: String, font: Font = .subheadline, alignment: HorizontalAlignment = .center) {
        self.presented = CloudflareErrorPresenter.present(raw)
        self.font = font
        self.alignment = alignment
    }

    var body: some View {
        VStack(alignment: alignment, spacing: DesignTokens.Spacing.sm) {
            Text(verbatim: presented.summary)
                .font(font)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(alignment == .center ? .center : .leading)
            if let detail = presented.detail {
                Button {
                    showsDetail.toggle()
                } label: {
                    Label(showsDetail ? "Hide Details" : "Details", systemImage: showsDetail ? AppSymbol.collapse : AppSymbol.disclosure)
                        .font(DesignTokens.Typography.caption)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("error-details-toggle")
                if showsDetail {
                    Text(verbatim: detail)
                        .font(DesignTokens.Typography.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

extension ToastManager {
    /// Error toast for text that may be a raw Cloudflare message: shows the localized summary only.
    func showError(raw message: String) {
        showError(LocalizedStringKey(CloudflareErrorPresenter.present(message).summary))
    }
}
