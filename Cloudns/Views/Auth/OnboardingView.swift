import SwiftUI

// MARK: - OnboardingView

/// First-run introduction: four pages, each a feature preview on a theme-tinted panel with a tag,
/// a one-line title and a short description. Skip or finish marks onboarding as seen.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppStorageKey.hasSeenOnboarding) private var hasSeenOnboarding = false
    @ObservedObject private var authManager = AppAuthManager.shared
    @State private var currentPage = 0

    private var pages: [OnboardingPage] {
        OnboardingPage.all(biometryIcon: authManager.biometryIcon, biometryBadge: authManager.biometryBadgeText)
    }

    private var isLastPage: Bool { currentPage == pages.count - 1 }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            topBar

            TabView(selection: $currentPage) {
                ForEach(pages) { page in
                    OnboardingPageView(page: page)
                        .tag(page.id)
                }
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .onChange(of: currentPage) { _ in
                HapticManager.selection()
            }

            VStack(spacing: DesignTokens.Spacing.xxl) {
                pageIndicator
                continueButton
            }
            // Same column cap as the login form, so the button does not stretch across
            // an iPad in landscape.
            .frame(maxWidth: DesignTokens.Layout.authColumnWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, DesignTokens.Spacing.page)
            .padding(.bottom, DesignTokens.Spacing.section)
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            AppBrandLabel()

            Spacer()

            // On the last page "Get Started" is the way out; Skip would repeat it.
            if !isLastPage {
                ShellBarButton(title: "Skip") {
                    completeOnboarding()
                }
            }
        }
        // Reserved height: Skip leaves on the last page, and the bar must not
        // shrink and pull the pages up with it.
        .frame(minHeight: DesignTokens.Touch.minimum)
        .padding(.horizontal, DesignTokens.Spacing.page)
        .padding(.top, DesignTokens.Spacing.xs)
    }

    private var pageIndicator: some View {
        PageIndicator(count: pages.count, current: currentPage)
    }

    private var continueButton: some View {
        Button {
            advance()
        } label: {
            Label(isLastPage ? LocalizedStringKey("Get Started") : LocalizedStringKey("Continue"),
                  systemImage: isLastPage ? AppSymbol.select : AppSymbol.next)
                .labelStyle(TrailingIconLabelStyle())
                .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: DesignTokens.Layout.actionButtonLabelMinHeight)
        }
        .accentProminentButton()
        .controlSize(.regular)
    }

    private func advance() {
        guard !isLastPage else {
            HapticManager.impact(.medium)
            completeOnboarding()
            return
        }
        HapticManager.impact(.light)
        withAnimation(reduceMotion ? DesignTokens.Motion.fast : DesignTokens.Motion.spring) {
            currentPage += 1
        }
    }

    private func completeOnboarding() {
        withAnimation(reduceMotion ? .none : DesignTokens.Motion.standard) {
            hasSeenOnboarding = true
        }
        dismiss()
    }
}
