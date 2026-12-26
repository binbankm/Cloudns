import SwiftUI

// MARK: - Settings rows

/// A row that leaves the app (system Settings, a web page): optional value, then the
/// external-link arrow instead of a chevron.
struct SettingsExternalRow: View {
    let icon: String
    let title: LocalizedStringKey
    var value: Text?
    var hint: LocalizedStringKey?
    let action: () -> Void

    var body: some View {
        Button {
            HapticManager.selection()
            action()
        } label: {
            HStack {
                FeatureRowLabel(title: title, icon: icon, identifier: "settings-\(icon)")
                Spacer(minLength: 8)
                if let value {
                    value
                        .displayValue()
                }
                Image(systemName: AppSymbol.externalLink)
                    .font(.footnote.weight(.semibold))
                    .subtleForeground()
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        // Plain style keeps the row in the normal text colors instead of the button tint.
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .accessibilityHint(hint.map { Text($0) } ?? Text(verbatim: ""))
    }
}

/// App name, version and build under the last settings group.
struct SettingsVersionFooter: View {
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        VStack(spacing: 2) {
            Text("Cloudns v\(version) (\(build))")
                .font(.caption)
            Text("Designed for Cloudflare Edge & Zero Trust")
                .font(.caption2)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, LayoutSpacing.grid)
    }
}

/// Fixed web pages the app links to.
enum AppLinks {
    /// The app's source repository.
    static let repository = URL(string: "https://github.com/binbankm/Cloudns")!
    /// Cloudflare's privacy policy (the app itself sends data only to Cloudflare).
    static let privacyPolicy = URL(string: "https://www.cloudflare.com/privacypolicy/")!
}
