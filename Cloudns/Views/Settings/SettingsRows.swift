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
            UnifiedEntryRow(
                title, systemImage: icon,
                accessory: .externalLink,
                identifier: "settings-\(icon)"
            ) {
                if let value {
                    value
                        .displayValue()
                        .lineLimit(1)
                        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                }
            }
            .unifiedCardRow()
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
        Text("Cloudns v\(version) (\(build))")
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
    }
}

/// Fixed web pages the app links to.
enum AppLinks {
    /// The app's source repository.
    static let repository = URL(string: "https://github.com/binbankm/Cloudns")!
    /// Cloudflare's privacy policy, labelled as Cloudflare's in Settings: the app
    /// also queries public DNS resolvers, RDAP registries, IP lookup providers and
    /// GitHub (update check), which this page does not cover.
    static let privacyPolicy = URL(string: "https://www.cloudflare.com/privacypolicy/")!
}

// MARK: - Trailing-badge list row

/// Settings list row whose badge/value sits on the trailing edge, so badges form one
/// aligned column down the card instead of trailing each title at a different x
/// (`IconListRow` puts its trailing view right after the title, which suits a badge
/// that belongs to the title, not a status column). Icon, title and subtitle metrics
/// match `IconListRow`; a `tone` icon uses the fixed status color, otherwise the
/// theme-colored outline glyph. Monochrome either way.
struct SettingsTrailingRow<Trailing: View>: View {
    let title: Text
    var subtitle: Text?
    let systemImage: String
    var tone: StatusTone?
    var isActive = true
    var subtitleLineLimit = 2
    var showsChevron = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            icon
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                title
                    .font(DesignTokens.Typography.body)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    subtitle
                        .font(DesignTokens.Typography.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                        .lineLimit(subtitleLineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignTokens.Spacing.md)
            trailing()
            if showsChevron {
                RowChevron()
            }
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
        .frame(minHeight: DesignTokens.Touch.minimum)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if let tone {
            Image(systemName: systemImage)
                .font(.system(size: DesignTokens.Icon.Spec.listRow.pointSize, weight: DesignTokens.Icon.Spec.listRow.weight))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tone.textColor)
                .frame(width: DesignTokens.Icon.Spec.listRow.columnWidth)
                .accessibilityHidden(true)
        } else {
            ListRowIcon(icon: systemImage, isActive: isActive)
        }
    }
}

extension SettingsTrailingRow where Trailing == EmptyView {
    init(
        title: Text, subtitle: Text? = nil, systemImage: String,
        tone: StatusTone? = nil, isActive: Bool = true,
        subtitleLineLimit: Int = 2, showsChevron: Bool = false
    ) {
        self.init(
            title: title, subtitle: subtitle, systemImage: systemImage, tone: tone,
            isActive: isActive, subtitleLineLimit: subtitleLineLimit,
            showsChevron: showsChevron
        ) { EmptyView() }
    }
}

// MARK: - Check for updates

/// Latest GitHub Release of binbankm/Cloudns, compared with the running version.
struct SettingsCheckUpdateRow: View {
    @Environment(\.openURL) private var openURL
    @State private var isChecking = false
    @State private var latest: (version: String, url: URL)?
    @State private var upToDate = false

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        if let latest {
            SettingsExternalRow(
                icon: AppSymbol.refresh, title: "Update Available",
                value: Text(verbatim: "v\(latest.version)")
            ) {
                openURL(latest.url)
            }
        } else {
            Button {
                Task { await check() }
            } label: {
                UnifiedEntryRow(
                    "Check for Updates", systemImage: AppSymbol.refresh,
                    accessory: .none,
                    identifier: "settings-check-update"
                ) {
                    if isChecking {
                        ProgressView()
                    } else if upToDate {
                        Text("Up to Date").displayValue()
                    }
                }
                .unifiedCardRow()
            }
            .buttonStyle(.plain)
            .disabled(isChecking)
        }
    }

    private func check() async {
        isChecking = true
        upToDate = false
        defer { isChecking = false }
        do {
            let url = URL(string: "https://api.github.com/repos/binbankm/Cloudns/releases/latest")!
            var request = URLRequest(url: url)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remote = release.tagName.hasPrefix("v") ? String(release.tagName.dropFirst()) : release.tagName
            // Only ever open the release page on github.com over HTTPS, whatever
            // the response contained.
            let page = URL(string: release.htmlURL)
            let isGitHubPage = page?.scheme?.lowercased() == "https"
                && page?.host?.lowercased() == "github.com"
            if Self.isNewer(remote, than: currentVersion), let page, isGitHubPage {
                latest = (remote, page)
            } else if Self.isNewer(remote, than: currentVersion) {
                throw URLError(.badServerResponse)
            } else {
                upToDate = true
            }
        } catch {
            ToastManager.shared.showError("Update Check Failed")
        }
    }

    static func isNewer(_ remote: String, than current: String) -> Bool {
        // Compare the numeric core only: "1.0.0-beta" is not newer than "1.0.0",
        // and a non-numeric component makes the tag uncomparable, not zero.
        func coreParts(_ version: String) -> [Int]? {
            let core = version.split(separator: "-", maxSplits: 1).first.map(String.init) ?? version
            let parts = core.split(separator: ".", omittingEmptySubsequences: false)
            guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else {
                return nil
            }
            return parts.map { Int($0) ?? 0 }
        }
        guard let remoteParts = coreParts(remote), let currentParts = coreParts(current) else {
            return false
        }
        for index in 0 ..< max(remoteParts.count, currentParts.count) {
            let remoteValue = index < remoteParts.count ? remoteParts[index] : 0
            let currentValue = index < currentParts.count ? currentParts[index] : 0
            if remoteValue != currentValue { return remoteValue > currentValue }
        }
        return false
    }
}

private struct GitHubRelease: Decodable {
    let tagName: String
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }
}
