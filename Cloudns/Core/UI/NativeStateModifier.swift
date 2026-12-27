import SwiftUI

// MARK: - NativeStateModifier & State Views

// Apple HIG Declarative state views conforming to standard iOS 16.0+ styling

public struct EmptyStateConfig {
    public let title: LocalizedStringKey
    public let systemImage: String
    public var description: LocalizedStringKey?
    public var actionTitle: LocalizedStringKey?
    public var action: (() -> Void)?

    public init(
        title: LocalizedStringKey,
        systemImage: String,
        description: LocalizedStringKey? = nil,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actionTitle = actionTitle
        self.action = action
    }
}

// MARK: - Native State Views (iOS 16+)

public struct NativeLoadingStateView: View {
    public let message: LocalizedStringKey

    public init(message: LocalizedStringKey = "Loading…") {
        self.message = message
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            ProgressView()
                .controlSize(.large)
            Text(message)
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.page.ignoresSafeArea())
    }
}

public struct NativeErrorStateView: View {
    public var title: LocalizedStringKey = "Unable to Load"
    public let message: LocalizedStringKey
    public var onRetry: (() -> Void)?
    /// Raw text, used to detect plan-restriction errors and offer an upgrade link.
    private var rawMessage: String?

    public init(title: LocalizedStringKey = "Unable to Load", message: LocalizedStringKey, onRetry: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.onRetry = onRetry
    }

    public init(title: LocalizedStringKey = "Unable to Load", message: String, onRetry: (() -> Void)? = nil) {
        self.title = title
        self.message = LocalizedStringKey(message)
        self.onRetry = onRetry
        self.rawMessage = message
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Image(systemName: AppSymbol.warning)
                .font(DesignTokens.Typography.emptyStateFont)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(StatusTone.warning.textColor)

            Text(title)
                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)

            if PlanErrorTranslator.isPlanRestriction(rawMessage) {
                Text(PlanErrorTranslator.localizedExplanation)
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DesignTokens.Spacing.xxxl)
            }

            Group {
                if let rawMessage {
                    ErrorMessageText(rawMessage)
                } else {
                    Text(message)
                        .font(DesignTokens.Typography.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.xxxl)

            if PlanErrorTranslator.isPlanRestriction(rawMessage) {
                CloudflareUpgradeLink()
            }

            if let onRetry {
                Button("Try Again", action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .padding(.top, DesignTokens.Spacing.sm)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.page.ignoresSafeArea())
    }
}

public struct NativeEmptyStateView: View {
    public let title: LocalizedStringKey
    @Environment(\.themeAccent) private var themeAccent
    public let systemImage: String
    public var description: LocalizedStringKey?
    public var actionTitle: LocalizedStringKey?
    public var action: (() -> Void)?

    public init(
        title: LocalizedStringKey,
        systemImage: String,
        description: LocalizedStringKey? = nil,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Image(systemName: ListRowIcon.outline(of: systemImage))
                .font(DesignTokens.Typography.emptyStateFont)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(themeAccent)

            Text(title)
                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)

            if let description {
                Text(description)
                    .font(DesignTokens.Typography.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(DesignTokens.Typography.lineSpacing)
                    .padding(.horizontal, DesignTokens.Spacing.xxxl)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .accentProminentButton()
                    .padding(.top, DesignTokens.Spacing.md)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.page.ignoresSafeArea())
    }
}

public struct NativeSearchEmptyStateView: View {
    public let query: String
    public var actionTitle: LocalizedStringKey?
    public var action: (() -> Void)?
    @Environment(\.themeAccent) private var themeAccent

    public init(query: String, actionTitle: LocalizedStringKey? = nil, action: (() -> Void)? = nil) {
        self.query = query
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Image(systemName: AppSymbol.search)
                .font(DesignTokens.Typography.emptyStateFont)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(themeAccent)

            Text("No Results for \"\(query)\"")
                .font(DesignTokens.Typography.title3.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)

            Text("Check the spelling or try a new search.")
                .font(DesignTokens.Typography.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(DesignTokens.Typography.lineSpacing)
                .padding(.horizontal, DesignTokens.Spacing.xxxl)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .accentProminentButton()
                    .padding(.top, DesignTokens.Spacing.md)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.Colors.page.ignoresSafeArea())
    }
}

// MARK: - View Extension

public extension View {
    /// Declarative view state overlay handling loading, errors, search results, and empty states.
    /// iOS 16.0+ compatible, replacing 30+ lines of duplicated branching in each screen.
    @ViewBuilder
    func listState(
        isLoading: Bool = false,
        loadingMessage: LocalizedStringKey = "Loading…",
        error: String? = nil,
        isEmpty: Bool = false,
        empty: EmptyStateConfig? = nil,
        searchQuery: String? = nil,
        searchEmptyActionTitle: LocalizedStringKey? = nil,
        searchEmptyAction: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil
    ) -> some View {
        overlay {
            // State swaps are instant, never animated: a fade here let the
            // list underneath (or the previous page, mid-transition) ghost
            // through the loading spinner.
            Group {
                if isLoading {
                    NativeLoadingStateView(message: loadingMessage)
                } else if let error, !error.isEmpty {
                    NativeErrorStateView(message: error, onRetry: onRetry)
                } else if let searchQuery, !searchQuery.isEmpty {
                    NativeSearchEmptyStateView(query: searchQuery, actionTitle: searchEmptyActionTitle, action: searchEmptyAction)
                } else if isEmpty, let empty {
                    NativeEmptyStateView(
                        title: empty.title,
                        systemImage: empty.systemImage,
                        description: empty.description,
                        actionTitle: empty.actionTitle,
                        action: empty.action
                    )
                }
            }
            .transaction { $0.animation = nil }
        }
    }

    /// Overload allowing direct parameter configuration without instantiating EmptyStateConfig.
    @ViewBuilder
    func listState(
        isLoading: Bool = false,
        loadingMessage: LocalizedStringKey = "Loading…",
        isEmpty: Bool = false,
        emptyTitle: LocalizedStringKey = "No Data",
        emptySystemImage: String = AppSymbol.inbox,
        emptyDescription: LocalizedStringKey? = nil,
        emptyActionTitle: LocalizedStringKey? = nil,
        emptyAction: (() -> Void)? = nil,
        isSearchEmpty: Bool = false,
        searchQuery: String = "",
        searchEmptyActionTitle: LocalizedStringKey? = nil,
        searchEmptyAction: (() -> Void)? = nil,
        errorMessage: LocalizedStringKey? = nil,
        retryAction: (() -> Void)? = nil
    ) -> some View {
        overlay {
            // State swaps are instant, never animated: a fade here let the
            // list underneath (or the previous page, mid-transition) ghost
            // through the loading spinner.
            Group {
                if isLoading {
                    NativeLoadingStateView(message: loadingMessage)
                } else if let errorMessage {
                    NativeErrorStateView(message: errorMessage, onRetry: retryAction)
                } else if isSearchEmpty && !searchQuery.isEmpty {
                    NativeSearchEmptyStateView(query: searchQuery, actionTitle: searchEmptyActionTitle, action: searchEmptyAction)
                } else if isEmpty {
                    NativeEmptyStateView(
                        title: emptyTitle,
                        systemImage: emptySystemImage,
                        description: emptyDescription,
                        actionTitle: emptyActionTitle,
                        action: emptyAction
                    )
                }
            }
            .transaction { $0.animation = nil }
        }
    }
}

// MARK: - Inline load status (detail pages that already show data passed in)

/// A card for detail pages that show data handed over from the list while extra
/// details load: a progress row on first load, and a retryable error card when loading fails.
/// Unlike the full-page state, it keeps the data that is already on screen visible.
public struct InlineLoadStatusSection: View {
    public let isLoading: Bool
    public let hasFetchedData: Bool
    public let errorMessage: String?
    public var onRetry: () -> Void

    public init(isLoading: Bool, hasFetchedData: Bool, errorMessage: String?, onRetry: @escaping () -> Void) {
        self.isLoading = isLoading
        self.hasFetchedData = hasFetchedData
        self.errorMessage = errorMessage
        self.onRetry = onRetry
    }

    public var body: some View {
        UnifiedLoadStatusCard(
            isLoading: isLoading, hasFetchedData: hasFetchedData,
            errorMessage: errorMessage, onRetry: onRetry
        )
    }
}
